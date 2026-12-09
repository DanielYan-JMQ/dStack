#!/usr/bin/env bash
#
# UI test: the dashboard page (modules/progress/server/static/index.html) in headless Chrome,
# against the real server and the fixed scenarios in modules/progress/e2e/scenarios.py.
# The browser checks live in modules/progress/e2e/check_ui.py: grouping, empty fields,
# escaping, the detail view, keyboard, acknowledge, search, a live update, reconnecting,
# the narrow layout and mock mode. This script adds the static checks.
# Skips (passes) when no Chrome is found. Set CHROME=/path/to/chrome to choose one.
# Set UI_SHOTS=<dir> to keep a screenshot of each step.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MOD="$HERE/../modules/progress"
rc=0
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }

if ! python3 -c "import sys; sys.path.insert(0, '$MOD/e2e'); import browser; sys.exit(0 if browser.find_chrome() else 1)"; then
  echo "  SKIP: no Chrome found (set CHROME=…)"; exit 0
fi

T="$(mktemp -d "${TMPDIR:-/tmp}/eureka_progress_ui.XXXXXX")"
export EUREKA_PROGRESS_DIR="$T/data" EUREKA_PROGRESS_POLL_S=0.3
export EUREKA_PROGRESS_PORT="$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])')"
URL="http://127.0.0.1:$EUREKA_PROGRESS_PORT"
python3 "$MOD/e2e/scenarios.py" "$EUREKA_PROGRESS_DIR"

# The checker stops the server to see the reconnecting state, then runs this to start it again.
START="python3 '$MOD/server/server.py' >> '$T/server.log' 2>&1 & echo \$!"
SPID="$(sh -c "$START")"
trap 'kill "$SPID" 2>/dev/null; rm -rf "$T"' EXIT
for _ in $(seq 1 50); do curl -sf "$URL/api/health" >/dev/null && break; sleep 0.1; done

out="$(python3 "$MOD/e2e/check_ui.py" --url "$URL" --data "$EUREKA_PROGRESS_DIR" \
        --server-pid "$SPID" --restart-cmd "kill \"\$SERVER_PID\"; sleep 3; $START" \
        ${UI_SHOTS:+--shots "$UI_SHOTS"})"
code=$?
echo "$out" | grep -E '^  (ok|FAIL):'
new="$(echo "$out" | sed -n 's/^SERVER_PID=//p')"
[ -n "$new" ] && SPID="$new"
[ $code -eq 0 ] || rc=1

# ---- static checks
ct="$(curl -s -o /dev/null -w '%{http_code} %{content_type}' "$URL/fonts/Barlow-Regular.woff2")"
[ "$ct" = "200 font/woff2" ] && ok "font files are served as font/woff2" || fail "font: $ct"
missing=""
for f in $(grep -oE 'url\("\./fonts/[^"]+"\)' "$MOD/server/static/index.html" | sed 's/url("\.\/fonts\///;s/")//' | sort -u); do
  [ -f "$MOD/server/static/fonts/$f" ] || missing="$missing $f"
done
[ -z "$missing" ] && ok "every font the page names exists in static/fonts" || fail "missing fonts:$missing"
[ -f "$MOD/server/static/fonts/LICENSES.txt" ] && ok "font licenses ship with the fonts" || fail "fonts/LICENSES.txt missing"
grep -oE '(src|href)="[^"]+"' "$MOD/server/static/index.html" | grep -qE 'https?://' \
  && fail "the page loads something from the network" || ok "the page loads nothing from the network"
grep -q "Traceback" "$T/server.log" && fail "server logged a traceback: $(grep -A4 Traceback "$T/server.log" | head -6)" \
  || ok "server log has no traceback"

exit $rc
