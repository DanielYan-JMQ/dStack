#!/usr/bin/env bash
# Headless Chrome test for bin/ui-probe (skips cleanly if no Chrome/Chromium is installed).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROBE="$ROOT/bin/ui-probe"

pass=0
fail=0
ok()  { pass=$((pass + 1)); echo "  ok: $1"; }
bad() { fail=$((fail + 1)); echo "FAIL: $1" >&2; }

if ! python3 -c "import importlib.util, importlib.machinery, sys; spec = importlib.util.spec_from_loader('u', importlib.machinery.SourceFileLoader('u', sys.argv[1])); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m); sys.exit(0 if m.find_chrome() else 1)" "$PROBE"; then
  echo "  SKIP: no Chrome or Playwright Chromium binary found"
  exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Minimal local web app with controlled input persistence + an intentional broken route
cat > "$TMP/srv.py" <<'PY'
import http.server, json, socketserver, sys

PORT = int(sys.argv[1])
HTML = """<!doctype html><html><head><title>Mini SPA</title></head><body>
  <h1>Preferences</h1>
  <input id="name" type="text" value="" />
  <button id="save" type="button">Save</button>
  <p id="status"></p>
  <script>
    const inp = document.getElementById('name');
    const st = document.getElementById('status');
    const saved = localStorage.getItem('pref_name') || '';
    inp.value = saved;
    if (saved) st.textContent = 'Saved: ' + saved;
    inp.addEventListener('input', () => { st.dataset.dirty = '1'; });
    document.getElementById('save').addEventListener('click', () => {
      localStorage.setItem('pref_name', inp.value);
      st.textContent = 'Saved: ' + inp.value;
    });
  </script>
</body></html>"""

BROKEN_HTML = """<!doctype html><html><head><title>Broken SPA</title></head><body>
  <h1>Broken</h1>
  <script>
    console.error("Hydration mismatch in PreferencesPanel");
    fetch("/api/fail");
    setTimeout(() => { throw new Error("Cannot read properties of undefined (reading 'name')"); }, 20);
  </script>
</body></html>"""

class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def do_GET(self):
        if self.path == "/broken":
            self.send_response(200); self.send_header("Content-Type", "text/html"); self.end_headers()
            self.wfile.write(BROKEN_HTML.encode())
        elif self.path == "/api/fail":
            self.send_response(500); self.end_headers(); self.wfile.write(b"boom")
        else:
            self.send_response(200); self.send_header("Content-Type", "text/html"); self.end_headers()
            self.wfile.write(HTML.encode())

socketserver.TCPServer.allow_reuse_address = True
with socketserver.TCPServer(("127.0.0.1", PORT), H) as httpd:
    httpd.serve_forever()
PY

PORT="$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')"

# 1. Clean interactive flow: fill -> click -> reload -> assert persisted text + screenshot
SHOT="$TMP/shot.png"
STEPS='[
  {"action":"fill","selector":"#name","value":"Ada Lovelace"},
  {"action":"click","selector":"#save"},
  {"action":"assert-text","selector":"#status","contains":"Saved: Ada Lovelace"},
  {"action":"reload"},
  {"action":"assert-text","selector":"#status","contains":"Saved: Ada Lovelace"}
]'
OUT_OK="$("$PROBE" --url "http://127.0.0.1:$PORT/" --serve "python3 $TMP/srv.py $PORT" --steps "$STEPS" --screenshot "$SHOT" --json)"
python3 - "$OUT_OK" "$SHOT" <<'PY' && ok "ui-probe passes fill -> click -> reload persistence and captures PNG screenshot" || bad "ui-probe clean flow failed: $OUT_OK"
import json, os, sys
d = json.loads(sys.argv[1])
assert d["status"] == "PASS", d
assert d["console_errors"] == [] and d["page_errors"] == [] and d["failed_requests"] == [], d
assert os.path.isfile(sys.argv[2]) and os.path.getsize(sys.argv[2]) > 500, sys.argv[2]
PY

# 2. Broken route catches console.error, uncaught pageerror, AND HTTP 500
set +e
OUT_BAD="$("$PROBE" --url "http://127.0.0.1:$PORT/broken" --serve "python3 $TMP/srv.py $PORT" --steps '[{"action":"wait","ms":200}]' --json)"
RC=$?
set -e
python3 - "$OUT_BAD" "$RC" <<'PY' && ok "ui-probe catches console.error, uncaught pageerror, and HTTP 500 (exit 1)" || bad "ui-probe missed runtime errors: $OUT_BAD"
import json, sys
d = json.loads(sys.argv[1])
rc = int(sys.argv[2])
assert rc == 1 and d["status"] == "FAIL", (rc, d)
assert any("Hydration mismatch" in e for e in d["console_errors"]), d["console_errors"]
assert any("Cannot read properties of undefined" in e for e in d["page_errors"]), d["page_errors"]
assert any(r["status"] == 500 and "/api/fail" in r["url"] for r in d["failed_requests"]), d["failed_requests"]
PY

echo "PASS: $pass  FAIL: $fail"
[ "$fail" -eq 0 ]
