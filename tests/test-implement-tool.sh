#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL="$ROOT/bin/implement-tool"

pass=0
fail=0
ok()  { pass=$((pass + 1)); echo "  ok: $1"; }
bad() { fail=$((fail + 1)); echo "FAIL: $1" >&2; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

make_repo() {
  local dir="$1"
  mkdir -p "$dir/src" "$dir/tests" "$dir/docs/agora/demo/outputs/units"
  cat > "$dir/src/base.py" <<'PY'
def base() -> int:
    return 1
PY
  cat > "$dir/tests/test_base.py" <<'PY'
import unittest
from src.base import base

class TestBase(unittest.TestCase):
    def test_base(self):
        self.assertEqual(base(), 1)
PY
  cat > "$dir/docs/agora/demo/outputs/design-approved.json" <<'JSON'
{
  "feature": "demo",
  "waves": [
    {"wave": 1, "parallel": ["unit-01", "unit-02"], "sequential": []},
    {"wave": 2, "parallel": ["unit-03"], "sequential": []},
    {"wave": 3, "parallel": ["unit-04", "unit-05"], "sequential": []},
    {"wave": 4, "parallel": ["unit-06"], "sequential": []}
  ],
  "units": [
    {"id": "unit-01", "depends_on": [], "files": ["src/a.py", "tests/test_a.py"], "shared_state": ["none"], "verify": "python3 -m unittest tests/test_a.py"},
    {"id": "unit-02", "depends_on": [], "files": ["src/b.py", "tests/test_b.py"], "shared_state": ["none"], "verify": "python3 -m unittest tests/test_b.py"},
    {"id": "unit-03", "depends_on": ["unit-01", "unit-02"], "files": ["src/store.py", "tests/test_store.py"], "shared_state": ["none"], "verify": "python3 -m unittest tests/test_store.py"},
    {"id": "unit-04", "depends_on": ["unit-03"], "files": ["src/runner.py"], "shared_state": ["none"], "verify": "python3 -c 'import src.runner'"},
    {"id": "unit-05", "depends_on": ["unit-03"], "files": ["src/api.py"], "shared_state": ["none"], "verify": "python3 -c 'import src.api'"},
    {"id": "unit-06", "depends_on": ["unit-04", "unit-05"], "files": ["src/cli.py"], "shared_state": ["none"], "verify": "python3 -c 'import src.cli'"}
  ]
}
JSON
  git -C "$dir" init -q -b main
  git -C "$dir" config user.email "test@example.com"
  git -C "$dir" config user.name "Test"
  git -C "$dir" add .
  git -C "$dir" commit -q -m "init"
}

echo "test-implement-tool"

# 1. Prep computes foundation wave (Wave 2: unit-03 has 2 direct dependents unit-04, unit-05)
#    and profile-scaled review checkpoints (fast=[], balanced=[], strict=[2] — foundation waves only).
R1="$TMP/r1"
make_repo "$R1"
F1="$R1/docs/agora/demo"

OUT_BAL="$("$TOOL" prep --feature-dir "$F1" --repo "$R1" --profile balanced --json)"
python3 - "$OUT_BAL" <<'PY' && ok "balanced prep computes foundation wave [2] and zero mid-build checkpoints" || bad "balanced checkpoints mismatch"
import json, sys
d = json.loads(sys.argv[1])
assert d["foundation_waves"] == [2], d
assert d["review_checkpoints"] == [], d
assert d["dispatch_mode"] == "wave", d
assert d["waves"][0]["mode"] == "parallel" and d["waves"][0]["units"] == ["unit-01", "unit-02"], d
PY

OUT_FAST="$("$TOOL" prep --feature-dir "$F1" --repo "$R1" --profile fast --only unit-01,unit-02 --json)"
python3 - "$OUT_FAST" <<'PY' && ok "fast prep with <=2 units picks inline mode and zero review checkpoints" || bad "fast inline prep failed"
import json, sys
d = json.loads(sys.argv[1])
assert d["review_checkpoints"] == [], d
assert d["dispatch_mode"] == "inline", d
assert d["unit_count"] == 2, d
PY

OUT_STRICT="$("$TOOL" prep --feature-dir "$F1" --repo "$R1" --profile strict --json)"
python3 - "$OUT_STRICT" <<'PY' && ok "strict prep checkpoints only foundation wave [2] (never final wave)" || bad "strict checkpoints mismatch"
import json, sys
d = json.loads(sys.argv[1])
assert d["foundation_waves"] == [2], d
assert d["review_checkpoints"] == [2], d
PY

OUT_STRICT_SER="$("$TOOL" prep --feature-dir "$F1" --repo "$R1" --profile strict --serial --json)"
python3 - "$OUT_STRICT_SER" <<'PY' && ok "strict --serial flattens waves and checkpoints only foundation wave [3]" || bad "strict serial failed"
import json, sys
d = json.loads(sys.argv[1])
assert len(d["waves"]) == 6, d
assert all(w["mode"] == "sequential" for w in d["waves"]), d
assert d["foundation_waves"] == [3], d
assert d["review_checkpoints"] == [3], d
PY

# 2. Full parallel Wave 1 mark -> gate (both units) -> wave-gate -> commit-wave (feature branch vs main)
"$TOOL" prep --feature-dir "$F1" --repo "$R1" --profile balanced --commit wave --reset >/dev/null
"$TOOL" mark --feature-dir "$F1" --repo "$R1" --wave 1 >/dev/null

cat > "$R1/src/a.py" <<'PY'
def a() -> int:
    return 10
PY
cat > "$R1/tests/test_a.py" <<'PY'
import unittest
from src.a import a
class TestA(unittest.TestCase):
    def test_a(self):
        self.assertEqual(a(), 10)
PY
cat > "$R1/src/b.py" <<'PY'
def b() -> int:
    return 20
PY
cat > "$R1/tests/test_b.py" <<'PY'
import unittest
from src.b import b
class TestB(unittest.TestCase):
    def test_b(self):
        self.assertEqual(b(), 20)
PY

"$TOOL" gate --feature-dir "$F1" --repo "$R1" --unit unit-01 >/dev/null && ok "parallel unit-01 passes gate in shared checkout" || bad "unit-01 gate failed"
"$TOOL" gate --feature-dir "$F1" --repo "$R1" --unit unit-02 >/dev/null && ok "parallel unit-02 passes gate in shared checkout" || bad "unit-02 gate failed"

WG1="$("$TOOL" wave-gate --feature-dir "$F1" --repo "$R1" --wave 1 --verify-cmd "python3 -m unittest discover -s tests" --json)"
python3 - "$WG1" <<'PY' && ok "wave-gate passes Wave 1 with 4 files and review_due=False" || bad "wave-gate failed"
import json, sys
d = json.loads(sys.argv[1])
assert d["status"] == "PASS", d
assert d["review_due"] is False, d
assert len(d["changed_files"]) == 4, d
PY

# 3. commit-wave refuses protected branch `main`
if "$TOOL" commit-wave --feature-dir "$F1" --repo "$R1" --wave 1 >/dev/null 2>&1; then
  bad "commit-wave should refuse main branch"
else
  ok "commit-wave refuses protected branch main"
fi

# 4. commit-wave refuses AI attribution in commit message
git -C "$R1" switch -q -c feature/demo
if "$TOOL" commit-wave --feature-dir "$F1" --repo "$R1" --wave 1 --message $'feat: wave 1\n\nCo-Authored-By: Claude <noreply@anthropic.com>' >/dev/null 2>&1; then
  bad "commit-wave should refuse AI attribution"
else
  ok "commit-wave refuses AI attribution"
fi

# 5. commit-wave commits ONLY Wave 1 files and leaves unrelated dirty file untouched
echo "unrelated" > "$R1/scratch.txt"
"$TOOL" commit-wave --feature-dir "$F1" --repo "$R1" --wave 1 >/dev/null
COMMITTED="$(git -C "$R1" show --name-only --pretty='' HEAD | sort | tr '\n' ' ')"
if [[ "$COMMITTED" == "src/a.py src/b.py tests/test_a.py tests/test_b.py " ]] && [[ -f "$R1/scratch.txt" ]]; then
  ok "commit-wave commits only Wave 1 files and preserves unrelated untracked file"
else
  bad "commit-wave file set wrong: $COMMITTED"
fi
rm -f "$R1/scratch.txt"

# 6. Undeclared edit fails gate closed
"$TOOL" mark --feature-dir "$F1" --repo "$R1" --wave 2 >/dev/null
cat > "$R1/src/store.py" <<'PY'
def store() -> int:
    return 30
PY
cat > "$R1/tests/test_store.py" <<'PY'
import unittest
from src.store import store
class TestStore(unittest.TestCase):
    def test_store(self):
        self.assertEqual(store(), 30)
PY
echo "# stray edit" >> "$R1/src/base.py"
if "$TOOL" gate --feature-dir "$F1" --repo "$R1" --unit unit-03 >/dev/null 2>&1; then
  bad "gate should reject undeclared edit to src/base.py"
else
  ok "gate rejects undeclared edit outside unit scope"
fi
git -C "$R1" checkout -q -- src/base.py

# 7. Failing Verify fails gate closed
cat > "$R1/tests/test_store.py" <<'PY'
import unittest
class TestStore(unittest.TestCase):
    def test_fail(self):
        self.assertEqual(1, 2)
PY
if "$TOOL" gate --feature-dir "$F1" --repo "$R1" --unit unit-03 >/dev/null 2>&1; then
  bad "gate should fail when Verify command exits non-zero"
else
  ok "gate fails closed when Verify command fails"
fi

# Fix test_store and pass Wave 2 (balanced: review_due=False; strict: foundation Wave 2 -> review_due=True!)
cat > "$R1/tests/test_store.py" <<'PY'
import unittest
from src.store import store
class TestStore(unittest.TestCase):
    def test_store(self):
        self.assertEqual(store(), 30)
PY
"$TOOL" gate --feature-dir "$F1" --repo "$R1" --unit unit-03 >/dev/null
WG2_BAL="$("$TOOL" wave-gate --feature-dir "$F1" --repo "$R1" --wave 2 --json)"
python3 - "$WG2_BAL" <<'PY' && ok "wave-gate leaves review_due=False on balanced Wave 2" || bad "balanced wave 2 review_due wrong"
import json, sys
d = json.loads(sys.argv[1])
assert d["status"] == "PASS" and d["review_due"] is False, d
PY
"$TOOL" prep --feature-dir "$F1" --repo "$R1" --profile strict >/dev/null
WG2_STR="$("$TOOL" wave-gate --feature-dir "$F1" --repo "$R1" --wave 2 --json)"
python3 - "$WG2_STR" <<'PY' && ok "wave-gate flags review_due=True on strict foundation Wave 2" || bad "strict wave 2 review_due wrong"
import json, sys
d = json.loads(sys.argv[1])
assert d["status"] == "PASS" and d["review_due"] is True, d
PY
"$TOOL" prep --feature-dir "$F1" --repo "$R1" --profile balanced >/dev/null

# 8. Worker commit inside unit triggers no-worker-commit error
"$TOOL" mark --feature-dir "$F1" --repo "$R1" --wave 3 >/dev/null
echo "x = 1" > "$R1/src/runner.py"
git -C "$R1" add src/runner.py
git -C "$R1" commit -q -m "illegal worker commit"
if "$TOOL" gate --feature-dir "$F1" --repo "$R1" --unit unit-04 >/dev/null 2>&1; then
  bad "gate should fail when worker advanced git HEAD"
else
  ok "gate catches illegal worker git commit"
fi
git -C "$R1" reset -q HEAD~1

# 9. Ruling & compaction resume via prep preserves done units and rulings
"$TOOL" ruling --feature-dir "$F1" --unit unit-03 --decision "Use WAL normal sync" --why "54ms benchmark" --cost "low, pragma change" >/dev/null
RESUME="$("$TOOL" prep --feature-dir "$F1" --repo "$R1" --profile balanced --json)"
STATUS="$("$TOOL" status --feature-dir "$F1" --json)"
python3 - "$RESUME" "$STATUS" <<'PY' && ok "prep resume + status preserve completed units, commits, and rulings across compaction" || bad "resume/status failed"
import json, sys
r = json.loads(sys.argv[1])
s = json.loads(sys.argv[2])
assert sorted(s["done"]) == ["unit-01", "unit-02", "unit-03"], s
assert len(s["rulings"]) == 1 and s["rulings"][0]["unit"] == "unit-03", s
assert "1" in s["commits"], s
assert r["next_wave"]["wave"] == 3, r
PY

# 10. [I-1] Concurrent parallel gate calls do not clobber each other in build-state.json
R2="$TMP/r2"
make_repo "$R2"
F2="$R2/docs/agora/demo"
"$TOOL" prep --feature-dir "$F2" --repo "$R2" --profile fast >/dev/null
"$TOOL" mark --feature-dir "$F2" --repo "$R2" --wave 1 >/dev/null
cat > "$R2/src/a.py" <<'PY'
def a() -> int:
    return 10
PY
cat > "$R2/tests/test_a.py" <<'PY'
import time, unittest
from src.a import a
class TestA(unittest.TestCase):
    def test_a(self):
        time.sleep(0.5)
        self.assertEqual(a(), 10)
PY
cat > "$R2/src/b.py" <<'PY'
def b() -> int:
    return 20
PY
cat > "$R2/tests/test_b.py" <<'PY'
import time, unittest
from src.b import b
class TestB(unittest.TestCase):
    def test_b(self):
        time.sleep(0.05)
        self.assertEqual(b(), 20)
PY
"$TOOL" gate --feature-dir "$F2" --repo "$R2" --unit unit-01 >/dev/null &
PID1=$!
"$TOOL" gate --feature-dir "$F2" --repo "$R2" --unit unit-02 >/dev/null &
PID2=$!
wait "$PID1" && wait "$PID2"
ST2="$("$TOOL" status --feature-dir "$F2" --json)"
python3 - "$ST2" <<'PY' && ok "concurrent parallel gate calls preserve both done states under flock (I-1)" || bad "concurrent gate lost update: $ST2"
import json, sys
s = json.loads(sys.argv[1])
assert sorted(s["done"]) == ["unit-01", "unit-02"], s
PY

# 11. [I-2] --strict-comments passes on clean 0-comment code and catches comment bloat / ALL-CAPS headings
"$TOOL" gate --feature-dir "$F2" --repo "$R2" --unit unit-01 --strict-comments >/dev/null && ok "--strict-comments passes cleanly on 0-comment code (I-2)" || bad "--strict-comments false-positived on clean code"
cat > "$R2/src/a.py" <<'PY'
# BLOATED SECTION HEADER
# narrating comment 1
# narrating comment 2
# narrating comment 3
# narrating comment 4
# narrating comment 5
# narrating comment 6
# narrating comment 7
# narrating comment 8
# narrating comment 9
# narrating comment 10
# narrating comment 11
# narrating comment 12
# narrating comment 13
# narrating comment 14
# narrating comment 15
# narrating comment 16
# narrating comment 17
# narrating comment 18
def a() -> int:
    return 10
PY
if "$TOOL" gate --feature-dir "$F2" --repo "$R2" --unit unit-01 --strict-comments >/dev/null 2>&1; then
  bad "--strict-comments should fail on comment-bloated / ALL-CAPS diff (I-2)"
else
  ok "--strict-comments rejects comment-bloated / ALL-CAPS diff (I-2)"
fi
cat > "$R2/src/a.py" <<'PY'
def a() -> int:
    return 10
PY
"$TOOL" gate --feature-dir "$F2" --repo "$R2" --unit unit-01 >/dev/null

# 12. [I-4] prep --only after completed Wave 1 resets renumbered Wave 1 to pending
"$TOOL" wave-gate --feature-dir "$F2" --repo "$R2" --wave 1 >/dev/null
ONLY3="$("$TOOL" prep --feature-dir "$F2" --repo "$R2" --only unit-03 --json)"
python3 - "$ONLY3" <<'PY' && ok "prep --only resets renumbered Wave 1 when wave membership changed (I-4)" || bad "prep --only reused stale wave status: $ONLY3"
import json, sys
d = json.loads(sys.argv[1])
assert d["next_wave"] is not None and d["next_wave"]["units"] == ["unit-03"], d
PY

# 13. [I-5] normalize_rel resolves relative symlinks to canonical repo paths
ln -s src "$R2/src_link"
python3 - "$ROOT/bin/implement-tool" "$R2" <<'PY' && ok "normalize_rel resolves relative symlinks identically to real paths (I-5)" || bad "normalize_rel symlink mismatch"
import importlib.machinery, importlib.util, sys
loader = importlib.machinery.SourceFileLoader("implement_tool", sys.argv[1])
spec = importlib.util.spec_from_loader(loader.name, loader)
mod = importlib.util.module_from_spec(spec)
loader.exec_module(mod)
r = sys.argv[2]
assert mod.normalize_rel(r, "src_link/a.py") == "src/a.py"
PY

# 14. coverage: unconfigured returns exit 2 by default and exit 0 SKIP with --allow-unconfigured
R3="$TMP/r3"
make_repo "$R3"
F3="$R3/docs/agora/demo"
if "$TOOL" coverage --feature-dir "$F3" --repo "$R3" >/dev/null 2>&1; then
  bad "coverage without config should exit 2"
else
  "$TOOL" coverage --feature-dir "$F3" --repo "$R3" --allow-unconfigured >/dev/null && ok "coverage handles unconfigured command (exit 2 vs --allow-unconfigured SKIP)" || bad "coverage --allow-unconfigured failed"
fi

# 15. coverage config cascade: .env < agora.project.json < agora.json < --coverage-cmd
cat > "$R3/.env" <<'ENV'
EUREKA_COVERAGE_CMD="python3 -c 'print(\"from-dotenv\")'"
ENV
OUT_ENV="$("$TOOL" coverage --feature-dir "$F3" --repo "$R3" --mark --json)"
python3 - "$OUT_ENV" <<'PY' && ok "coverage resolves EUREKA_COVERAGE_CMD from .env" || bad "dotenv coverage resolution failed: $OUT_ENV"
import json, sys
d = json.loads(sys.argv[1])
assert d["status"] == "PASS" and d["source"].endswith("/.env"), d
PY

cat > "$R3/docs/agora/agora.project.json" <<'JSON'
{"coverage_cmd": "python3 -c 'print(\"from-project\")'"}
JSON
OUT_PROJ="$("$TOOL" coverage --feature-dir "$F3" --repo "$R3" --json)"
python3 - "$OUT_PROJ" <<'PY' && ok "agora.project.json overrides .env coverage_cmd" || bad "project coverage override failed"
import json, sys
d = json.loads(sys.argv[1])
assert d["status"] == "PASS" and d["source"].endswith("agora.project.json"), d
PY

# 16. coverage --tests-only passes on test-only gap fix and rejects prod file edit
"$TOOL" coverage --feature-dir "$F3" --repo "$R3" --mark --coverage-cmd "python3 -m unittest discover -s tests" >/dev/null
cat > "$R3/tests/test_extra.py" <<'PY'
import unittest
class TestExtra(unittest.TestCase):
    def test_ok(self):
        self.assertTrue(True)
PY
"$TOOL" coverage --feature-dir "$F3" --repo "$R3" --tests-only --coverage-cmd "python3 -m unittest discover -s tests" >/dev/null \
  && ok "coverage --tests-only passes when only test files change" \
  || bad "coverage --tests-only failed on test-only edit"

echo "x = 2" >> "$R3/src/base.py"
if "$TOOL" coverage --feature-dir "$F3" --repo "$R3" --tests-only --coverage-cmd "python3 -m unittest discover -s tests" >/dev/null 2>&1; then
  bad "coverage --tests-only should reject production file edit"
else
  ok "coverage --tests-only rejects production file edit"
fi
git -C "$R3" checkout -q -- src/base.py

# 17. Anti-gaming rejects newly added `# pragma: no cover` in both coverage and gate
cat > "$R3/tests/test_extra.py" <<'PY'
import unittest
class TestExtra(unittest.TestCase):
    def test_ok(self):
        if False:  # pragma: no cover
            pass
        self.assertTrue(True)
PY
if "$TOOL" coverage --feature-dir "$F3" --repo "$R3" --tests-only --coverage-cmd "python3 -m unittest discover -s tests" >/dev/null 2>&1; then
  bad "coverage should reject newly added pragma: no cover"
else
  ok "coverage rejects newly added pragma: no cover"
fi
rm -f "$R3/tests/test_extra.py"

"$TOOL" prep --feature-dir "$F3" --repo "$R3" --profile fast >/dev/null
"$TOOL" mark --feature-dir "$F3" --repo "$R3" --wave 1 >/dev/null
cat > "$R3/src/a.py" <<'PY'
def a(x: int) -> int:
    if x < 0:  # pragma: no cover
        return 0
    return x
PY
cat > "$R3/tests/test_a.py" <<'PY'
import unittest
from src.a import a
class TestA(unittest.TestCase):
    def test_a(self):
        self.assertEqual(a(1), 1)
PY
if "$TOOL" gate --feature-dir "$F3" --repo "$R3" --unit unit-01 >/dev/null 2>&1; then
  bad "gate should reject newly added pragma: no cover in production code"
else
  ok "gate rejects newly added pragma: no cover in production code"
fi

# 18. Foundation-wave detection handles deep linear chains (fallback) and excludes 2-wave fan-in
R4="$TMP/r4"
mkdir -p "$R4/src" "$R4/docs/agora/chain/outputs/units" "$R4/docs/agora/fanin/outputs/units"
git -C "$R4" init -q -b main
git -C "$R4" config user.email "test@example.com"
git -C "$R4" config user.name "Test"
cat > "$R4/docs/agora/chain/outputs/design-approved.json" <<'JSON'
{
  "feature": "chain",
  "waves": [
    {"wave": 1, "parallel": ["unit-01"], "sequential": []},
    {"wave": 2, "parallel": ["unit-02"], "sequential": []},
    {"wave": 3, "parallel": ["unit-03"], "sequential": []},
    {"wave": 4, "parallel": ["unit-04"], "sequential": []}
  ],
  "units": [
    {"id": "unit-01", "depends_on": [], "files": ["src/schema.py"], "shared_state": ["none"], "verify": "true"},
    {"id": "unit-02", "depends_on": ["unit-01"], "files": ["src/store.py"], "shared_state": ["none"], "verify": "true"},
    {"id": "unit-03", "depends_on": ["unit-02"], "files": ["src/service.py"], "shared_state": ["none"], "verify": "true"},
    {"id": "unit-04", "depends_on": ["unit-03"], "files": ["src/cli.py"], "shared_state": ["none"], "verify": "true"}
  ]
}
JSON
cat > "$R4/docs/agora/fanin/outputs/design-approved.json" <<'JSON'
{
  "feature": "fanin",
  "waves": [
    {"wave": 1, "parallel": ["unit-01", "unit-02"], "sequential": []},
    {"wave": 2, "parallel": ["unit-03"], "sequential": []}
  ],
  "units": [
    {"id": "unit-01", "depends_on": [], "files": ["src/x.py"], "shared_state": ["none"], "verify": "true"},
    {"id": "unit-02", "depends_on": [], "files": ["src/y.py"], "shared_state": ["none"], "verify": "true"},
    {"id": "unit-03", "depends_on": ["unit-01", "unit-02"], "files": ["src/join.py"], "shared_state": ["none"], "verify": "true"}
  ]
}
JSON
git -C "$R4" add .
git -C "$R4" commit -q -m "init"

OUT_CHAIN="$("$TOOL" prep --feature-dir "$R4/docs/agora/chain" --repo "$R4" --profile strict --json)"
python3 - "$OUT_CHAIN" <<'PY' && ok "deep 4-wave linear chain marks root Wave 1 as strict foundation checkpoint" || bad "chain foundation wave mismatch"
import json, sys
d = json.loads(sys.argv[1])
assert d["foundation_waves"] == [1], d
assert d["review_checkpoints"] == [1], d
PY

OUT_FANIN="$("$TOOL" prep --feature-dir "$R4/docs/agora/fanin" --repo "$R4" --profile strict --json)"
python3 - "$OUT_FANIN" <<'PY' && ok "2-wave fan-in has zero foundation checkpoints (verify-run reviews whole branch)" || bad "fan-in foundation wave mismatch"
import json, sys
d = json.loads(sys.argv[1])
assert d["foundation_waves"] == [], d
assert d["review_checkpoints"] == [], d
PY

echo "PASS: $pass  FAIL: $fail"
[ "$fail" -eq 0 ]
