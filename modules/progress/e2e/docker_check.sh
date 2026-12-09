#!/usr/bin/env bash
#
# docker_check — build the dashboard image from this checkout and check it end to end, next to
# (never instead of) the real dashboard: its own image tag, container name, port and a throwaway
# data folder. Checks the API, the page, the fonts, and a live update through the bind mount.
#
#   bash modules/progress/e2e/docker_check.sh [--keep]     # --keep leaves the container running
#
# Prints ok:/FAIL: lines; exits 1 on any failure; exits 0 with SKIP when docker is not running.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MOD="$(dirname "$HERE")"
NAME=eureka-progress-verify
TAG=eureka-progress:verify
rc=0
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }

docker info >/dev/null 2>&1 || { echo "  SKIP: docker is not running"; exit 0; }
PORT="$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])')"
DATA="$(mktemp -d "${TMPDIR:-/tmp}/eureka_progress_docker.XXXXXX")"
chmod 755 "$DATA"
cleanup() {
  [ "${1:-}" = keep ] || docker rm -f "$NAME" >/dev/null 2>&1
  [ "${1:-}" = keep ] || rm -rf "$DATA"
}
trap 'cleanup ${KEEP:-}' EXIT
[ "${1:-}" = "--keep" ] && KEEP=keep

python3 "$HERE/scenarios.py" "$DATA"
docker rm -f "$NAME" >/dev/null 2>&1
docker build -q -t "$TAG" "$MOD" >/dev/null && ok "image builds from this checkout" || { fail "docker build"; exit 1; }
docker run -d --name "$NAME" -p "127.0.0.1:$PORT:47821" -v "$DATA:/data:ro" "$TAG" >/dev/null \
  && ok "container starts (port $PORT, data read-only)" || { fail "docker run"; exit 1; }
URL="http://127.0.0.1:$PORT"
for _ in $(seq 1 50); do curl -sf "$URL/api/health" >/dev/null && break; sleep 0.2; done

curl -sf "$URL/api/health" | grep -q '"ok": true' && ok "health answers" || fail "health"
n="$(curl -sf "$URL/api/runs" | python3 -c 'import json,sys;print(len(json.load(sys.stdin)))')"
[ "$n" -ge 5 ] && ok "the API lists the seeded runs ($n)" || fail "runs listed: $n"
page="$(curl -sf "$URL/")"; grep -q "eureka progress" <<<"$page" && ok "the page is served" || fail "page"
ct="$(curl -s -o /dev/null -w '%{http_code} %{content_type}' "$URL/fonts/Cinzel-Bold.woff2")"
[ "$ct" = "200 font/woff2" ] && ok "fonts are in the image" || fail "font: $ct"
python3 "$HERE/scenarios.py" "$DATA" --late
seen=""
for _ in $(seq 1 20); do
  curl -sf "$URL/api/runs" | grep -q '"ui-late"' && { seen=1; break; }; sleep 0.5
done
[ -n "$seen" ] && ok "a run written on the host appears through the bind mount" || fail "live update not seen"
docker exec "$NAME" sh -c 'touch /data/x 2>/dev/null' && fail "the data folder is writable in the container" \
  || ok "the data folder is read-only in the container"
[ "$(docker inspect -f '{{.Config.User}}' "$NAME")" = "nobody" ] && ok "the server runs as nobody" || fail "container user"
docker logs "$NAME" 2>&1 | grep -q Traceback && fail "container logged a traceback" || ok "container log has no traceback"
[ -n "${KEEP:-}" ] && echo "  kept: $URL (remove with: docker rm -f $NAME)"
exit $rc
