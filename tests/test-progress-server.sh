#!/usr/bin/env bash
#
# Unit test: modules/progress/server/server.py — JSON API, live SSE updates, path safety.
# Runs the server directly (no Docker) on a free local port against a throwaway data folder.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
P="$HERE/../bin/progress"
S="$HERE/../modules/progress/server/server.py"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/eureka_progress_srv.XXXXXX")"
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }
export EUREKA_PROGRESS_DIR="$T/p" EUREKA_PROGRESS_POLL_S=0.2
unset EUREKA_RUN_ID EUREKA_TASK
export CLAUDE_CODE_SESSION_ID="srv-test"
PORT="$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])')"
URL="http://127.0.0.1:$PORT"
J() { python3 -c "import json,sys;d=json.load(sys.stdin);print($1)"; }

run="$("$P" run start "Server test" --skill prd-edd)"
"$P" start edd "Engineering design" --kind stage
"$P" log "$(python3 -c "print('y'*5000)")"

EUREKA_PROGRESS_PORT="$PORT" python3 "$S" > "$T/server.log" 2>&1 &
SPID=$!; disown $SPID
trap 'kill $SPID $CPID 2>/dev/null; rm -rf "$T"' EXIT
for _ in $(seq 1 50); do curl -sf "$URL/api/health" >/dev/null && break; sleep 0.1; done

curl -sf "$URL/api/health" | J "d['ok']" | grep -qx True && ok "health answers" || fail "health: $(cat "$T/server.log")"
curl -sf "$URL/api/runs" | J "[r['id'] for r in d]" | grep -q "$run" && ok "/api/runs lists the run" || fail "runs list"
curl -sf "$URL/api/runs/$run" | J "d['tasks'][0]['title']" | grep -qx "Engineering design" \
  && ok "/api/runs/<id> returns the task tree" || fail "detail"
ev="$(curl -sf "$URL/api/runs/$run/events?after=1")"
echo "$ev" | J "d['events'][0]['type']" | grep -qx task.start && ok "/events?after=N pages raw events" || fail "events: $ev"
blob="$(echo "$ev" | J "d['events'][1]['data']['blobs']['msg']")"
[ -n "$blob" ] && curl -sf "$URL/api/runs/$run/$blob" | grep -q yyyy && ok "a blob is served as text" || fail "blob $blob"
code="$(curl -s -o /dev/null -w '%{http_code}' "$URL/api/runs/$run/blobs/..%2F..%2Fevents.jsonl")"
[ "$code" = 404 ] && ok "blob path traversal refused" || fail "traversal code $code"
code="$(curl -s -o /dev/null -w '%{http_code}' "$URL/..%2F..%2Fprogress_core.py")"
[ "$code" = 404 ] && ok "static path traversal refused" || fail "static traversal code $code"
page="$(curl -sf "$URL/")"; grep -q "eureka progress" <<<"$page" && ok "page served at /" || fail "index"

# live: a new run and a task change arrive on the stream without a reload
curl -sN "$URL/api/stream" > "$T/sse" 2>/dev/null & CPID=$!; disown $CPID
sleep 0.5
run2="$(CLAUDE_CODE_SESSION_ID=srv-2 "$P" run start "Second tab")"
"$P" end edd --status done
sleep 1
grep -q '^event: runs' "$T/sse" && ok "stream sends all runs on connect" || fail "no runs event"
grep -A1 '^event: run$' "$T/sse" | grep -q "$run2" && ok "a new run arrives live" || fail "new run not streamed"
grep -A1 '^event: run$' "$T/sse" | grep "\"$run\"" | grep -q '"done": 1' && ok "a task end arrives live" || fail "task end not streamed"
kill $CPID 2>/dev/null

curl -sN --max-time 1 "$URL/api/stream?run=$run" > "$T/sse1" 2>/dev/null
grep -q '^event: detail' "$T/sse1" && ok "per-run stream sends the full run" || fail "detail stream"
code="$(curl -s -o /dev/null -w '%{http_code}' "$URL/api/runs/nope-123")"
[ "$code" = 404 ] && ok "unknown run is 404" || fail "unknown run code $code"

exit $rc
