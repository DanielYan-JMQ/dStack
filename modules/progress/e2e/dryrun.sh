#!/usr/bin/env bash
#
# dryrun — run a script of a skill's progress calls in a sandbox, then lint every run it made.
# For skill authors: write one script per exit path of the skill (success, a child fails, the
# user says no, nested under another run) and check each one here before the skill ships.
#
#   bash modules/progress/e2e/dryrun.sh <script.sh> [--strict] [--ui]
#
# The sandbox:
#   - EUREKA_PROGRESS_DIR is a temp folder: the real ~/.claude/eureka-progress is not touched
#   - CLAUDE_CODE_SESSION_ID is a fake id, so `progress run start` binds as in a real tab
#   - `progress` and `claude-dispatch` from this checkout are first on PATH
#   - `claude` is a stub: it prints "stub reply" and exits 0. A child fails (exit 3) when its
#     EUREKA_TASK matches the regex in $STUB_FAIL. $STUB_SLEEP seconds of delay (default 0)
#   - HOME is a temp folder, so claude-dispatch's account state stays apart
#
# After the script: prints `progress status` and `progress check` for every run.
# Exit 1 when any check has an error (with --strict: an error or a warning).
# --ui starts a dashboard on a free port for the sandbox data and leaves it running, so you can
# look at the result; the last line tells how to stop it.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
SCRIPT=""; STRICT=""; UI=""
for a in "$@"; do
  case "$a" in
    --strict) STRICT=1 ;;
    --ui) UI=1 ;;
    -h|--help) sed -n '3,22p' "$0"; exit 0 ;;
    *) SCRIPT="$a" ;;
  esac
done
[ -f "$SCRIPT" ] || { echo "usage: dryrun.sh <script.sh> [--strict] [--ui]" >&2; exit 2; }
SCRIPT="$(cd "$(dirname "$SCRIPT")" && pwd)/$(basename "$SCRIPT")"   # the script runs from the sandbox

SB="$(mktemp -d "${TMPDIR:-/tmp}/eureka_progress_dryrun.XXXXXX")"
mkdir -p "$SB/data" "$SB/bin" "$SB/home/.claude"
cat > "$SB/bin/claude" <<'STUB'
#!/usr/bin/env bash
cat >/dev/null
sleep "${STUB_SLEEP:-0}"
if [ -n "${STUB_FAIL:-}" ] && [[ "${EUREKA_TASK:-}" =~ $STUB_FAIL ]]; then echo "stub failure"; exit 3; fi
echo "stub reply"
STUB
chmod +x "$SB/bin/claude"
ln -s "$ROOT/bin/progress" "$SB/bin/progress"
ln -s "$ROOT/bin/claude-dispatch" "$SB/bin/claude-dispatch"

echo "== script: $SCRIPT (sandbox $SB)"
( cd "$SB" && env -u EUREKA_RUN_ID -u EUREKA_TASK -u EUREKA_TAB \
    EUREKA_PROGRESS_DIR="$SB/data" CLAUDE_CODE_SESSION_ID="dryrun-$$" HOME="$SB/home" \
    PATH="$SB/bin:$PATH" bash "$SCRIPT" )
echo "== script exit: $?"

export EUREKA_PROGRESS_DIR="$SB/data"
rc=0
runs="$(ls "$SB/data/runs" 2>/dev/null)"
[ -n "$runs" ] || { echo "FAIL: the script made no run"; exit 1; }
for r in $runs; do
  echo
  "$ROOT/bin/progress" status "$r"
  out="$("$ROOT/bin/progress" check "$r")"; code=$?
  echo "$out"
  [ $code -eq 0 ] || rc=1
  [ -n "$STRICT" ] && grep -q '^WARN' <<<"$out" && rc=1
done
echo
[ $rc -eq 0 ] && echo "DRYRUN: PASS" || echo "DRYRUN: FAIL"

if [ -n "$UI" ]; then
  PORT="$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])')"
  EUREKA_PROGRESS_PORT="$PORT" nohup python3 "$ROOT/modules/progress/server/server.py" >"$SB/server.log" 2>&1 &
  echo "dashboard: http://127.0.0.1:$PORT/   (stop: kill $! && rm -rf $SB)"
else
  rm -rf "$SB"
fi
exit $rc
