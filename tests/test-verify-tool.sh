#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOL="$ROOT/bin/verify-tool"

pass=0
fail=0
ok()  { pass=$((pass + 1)); echo "  ok: $1"; }
bad() { fail=$((fail + 1)); echo "FAIL: $1" >&2; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

R="$TMP/repo"
mkdir -p "$R/src"
cat > "$R/src/calc.py" <<'PY'
def apply_discount(total: int, pct: int) -> int:
    if pct < 0 or pct > 100:
        raise ValueError("bad pct")
    return total - (total * pct // 100)
PY
git -C "$R" init -q -b main
git -C "$R" config user.email "t@example.com"
git -C "$R" config user.name "Test"
git -C "$R" add .
git -C "$R" commit -q -m "init"

git -C "$R" checkout -q -b feat/discount
cat > "$R/src/calc.py" <<'PY'
def apply_discount(total: int, pct: int) -> int:
    if pct < 0:
        raise ValueError("bad pct")
    return total - (total * pct // 100)
PY
git -C "$R" add src/calc.py
git -C "$R" commit -q -m "change guard"

F="$R/docs/agora/discount"
mkdir -p "$F/outputs"
cat > "$F/outputs/requirement.md" <<'MD'
# Requirement Brief: Discount
## Done when
1. **REQ-1:** Reject `pct > 100` with `ValueError`.
2. **REQ-2:** Reject `pct < 0` with `ValueError`.
MD

echo "test-verify-tool"

# 1. prep writes verify-meta.json, extracts REQ-1/REQ-2, and captures diff patch
"$TOOL" prep --feature-dir "$F" --repo "$R" --base main >/dev/null
[ -f "$F/outputs/verify-meta.json" ] && grep -q '"REQ-1"' "$F/outputs/verify-meta.json" && grep -q '"src/calc.py"' "$F/outputs/verify-meta.json" \
  && ok "prep extracts REQ IDs and captures branch diff metadata" || bad "prep failed"

# 2. valid NEEDS REVISION report passes with 0 errors and 0 warnings
cat > "$F/outputs/verify-report.md" <<'MD'
# Verification Report: Discount

Mode: full
Range: `main..HEAD`

## Summary
Removed upper bound check allows negative totals when `pct > 100`.

## Requirement coverage
| Requirement | Status | Evidence |
|---|---|---|
| REQ-1 | FAIL | `src/calc.py:2` dropped `pct > 100` guard |
| REQ-2 | PASS | `src/calc.py:2-3` rejects `pct < 0` |

## Executed checks
- `python3 -c "import src.calc; print(src.calc.apply_discount(100, 150))"` -> exit 0 (printed `-50`)

## Findings
### F-1: P1 — `src/calc.py:2` (missing upper bound check)
- **Proof:** L4 `python3 -c "import src.calc; print(src.calc.apply_discount(100, 150))"` printed `-50`
- **Impact:** missing upper bound lets `pct > 100` produce negative totals (breaks REQ-1).
- **Fix:** `if pct < 0 or pct > 100:`

## Needs proof
- None.

## Verdict
VERDICT: NEEDS REVISION
BLOCKERS: 1
MD

"$TOOL" check --feature-dir "$F" --repo "$R" | grep -q "0 errors, 0 warnings" \
  && ok "check passes valid NEEDS REVISION report with 0 errors and 0 warnings" || bad "valid report failed check"

# 3. Rejects APPROVED when BLOCKERS > 0 or REQ is FAIL
sed 's|VERDICT: NEEDS REVISION|VERDICT: APPROVED|' "$F/outputs/verify-report.md" > "$F/outputs/verify-report.md.tmp"
mv "$F/outputs/verify-report.md.tmp" "$F/outputs/verify-report.md"
if "$TOOL" check --feature-dir "$F" --repo "$R" >/dev/null 2>&1; then
  bad "check should reject APPROVED with blockers/failing REQ"
else
  ok "check rejects VERDICT: APPROVED when blockers > 0 or REQ fails"
fi
sed 's|VERDICT: APPROVED|VERDICT: NEEDS REVISION|' "$F/outputs/verify-report.md" > "$F/outputs/verify-report.md.tmp"
mv "$F/outputs/verify-report.md.tmp" "$F/outputs/verify-report.md"

# 4. Rejects wrong BLOCKERS count
sed 's|BLOCKERS: 1|BLOCKERS: 0|' "$F/outputs/verify-report.md" > "$F/outputs/verify-report.md.tmp"
mv "$F/outputs/verify-report.md.tmp" "$F/outputs/verify-report.md"
if "$TOOL" check --feature-dir "$F" --repo "$R" >/dev/null 2>&1; then
  bad "check should reject wrong BLOCKERS count"
else
  ok "check rejects mismatched BLOCKERS count"
fi
sed 's|BLOCKERS: 0|BLOCKERS: 1|' "$F/outputs/verify-report.md" > "$F/outputs/verify-report.md.tmp"
mv "$F/outputs/verify-report.md.tmp" "$F/outputs/verify-report.md"

# 5. Rejects P1 at L2 inside Findings (must be in Needs proof)
sed 's|Proof:\*\* L4|Proof:** L2|' "$F/outputs/verify-report.md" > "$F/outputs/verify-report.md.tmp"
mv "$F/outputs/verify-report.md.tmp" "$F/outputs/verify-report.md"
if "$TOOL" check --feature-dir "$F" --repo "$R" >/dev/null 2>&1; then
  bad "check should reject P1 at L2 inside Findings"
else
  ok "check rejects P1 at L2 inside Findings (must move to Needs proof)"
fi
sed 's|Proof:\*\* L2|Proof:** L4|' "$F/outputs/verify-report.md" > "$F/outputs/verify-report.md.tmp"
mv "$F/outputs/verify-report.md.tmp" "$F/outputs/verify-report.md"

# 6. Rejects missing REQ-2 in Requirement coverage
sed '/REQ-2/d' "$F/outputs/verify-report.md" > "$F/outputs/verify-report.md.tmp"
mv "$F/outputs/verify-report.md.tmp" "$F/outputs/verify-report.md"
if "$TOOL" check --feature-dir "$F" --repo "$R" >/dev/null 2>&1; then
  bad "check should reject missing REQ-2 in Requirement coverage"
else
  ok "check rejects missing upstream REQ-2 in Requirement coverage"
fi

# 7. Rejects out-of-bounds citation
cat > "$F/outputs/verify-report.md" <<'MD'
# Verification Report: Discount
## Summary
Clean.
## Requirement coverage
| REQ-1 | PASS | `src/calc.py:99` |
| REQ-2 | PASS | `src/calc.py:2` |
## Executed checks
- `python3 -m unittest` -> exit 0 (2 passed)
## Findings
None found.
## Needs proof
None.
## Verdict
VERDICT: APPROVED
BLOCKERS: 0
MD
if "$TOOL" check --feature-dir "$F" --repo "$R" >/dev/null 2>&1; then
  bad "check should reject out-of-bounds src/calc.py:99"
else
  ok "check rejects out-of-bounds citation src/calc.py:99"
fi

# 8. Rejects modified production file (read-only invariant)
sed 's|src/calc.py:99|src/calc.py:2|' "$F/outputs/verify-report.md" > "$F/outputs/verify-report.md.tmp"
mv "$F/outputs/verify-report.md.tmp" "$F/outputs/verify-report.md"
echo "# stray edit" >> "$R/src/calc.py"
if "$TOOL" check --feature-dir "$F" --repo "$R" >/dev/null 2>&1; then
  bad "check should reject modified production file"
else
  ok "check enforces read-only repo invariant"
fi
git -C "$R" checkout -- src/calc.py

# 9. Clean APPROVED report passes when all REQs PASS and BLOCKERS: 0
"$TOOL" check --feature-dir "$F" --repo "$R" | grep -q "verdict=APPROVED" \
  && ok "check passes clean APPROVED report" || bad "clean APPROVED report failed"

# 10. Remediation loop: fix-prep -> fix-gate -> auto scoped reverify
cat > "$F/outputs/verify-report.md" <<'MD'
# Verification Report: Discount
Mode: full
Range: `main..HEAD`
## Summary
Missing upper bound.
## Requirement coverage
| REQ-1 | FAIL | `src/calc.py:2` |
| REQ-2 | PASS | `src/calc.py:2` |
## Executed checks
- `python3 -c "import src.calc; print(src.calc.apply_discount(100, 150))"` -> exit 0 (`-50`)
## Findings
### F-1: P1 — `src/calc.py:2` (missing upper bound)
- **Proof:** L4 `python3 -c "import src.calc; print(src.calc.apply_discount(100, 150))"` printed `-50`
- **Impact:** negative total on `pct > 100`.
- **Fix:** `if pct < 0 or pct > 100:`
### F-2: P2 — `src/calc.py:1` (minor style)
- **Impact:** docstring absent.
- **Fix:** defer.
## Needs proof
- None.
## Verdict
VERDICT: NEEDS REVISION
BLOCKERS: 1
MD

"$TOOL" fix-prep --feature-dir "$F" --repo "$R" >/dev/null
[ -f "$F/outputs/fix-state.json" ] && grep -q '"F-1"' "$F/outputs/fix-state.json" && grep -q '"F-2"' "$F/outputs/fix-state.json" \
  && ok "fix-prep parses F-1/F-2 and saves pre_fix_ref in fix-state.json" || bad "fix-prep failed"

# 11. fix-gate rejects missing disposition (F-2 omitted)
cat > "$F/outputs/fix-log.md" <<'MD'
# Fix Log
Test command: `python3 -c "import src.calc; src.calc.apply_discount(100, 10)"` (1 -> 2 passed)
- **F-1:** FIXED — restored upper bound at `src/calc.py:2`
MD
if "$TOOL" fix-gate --feature-dir "$F" --repo "$R" >/dev/null 2>&1; then
  bad "fix-gate should reject missing F-2 disposition"
else
  ok "fix-gate rejects dropped finding F-2 in fix-log.md"
fi

# 11b. fix-gate rejects FIXED entry without file:line citation
cat > "$F/outputs/fix-log.md" <<'MD'
# Fix Log
Test command: `python3 -c "import src.calc; src.calc.apply_discount(100, 10)"`
- **F-1:** FIXED — restored upper bound
- **F-2:** DEFERRED — minor docstring deferred
MD
cat > "$F/outputs/follow-ups.md" <<'MD'
- F-2: minor docstring cleanup deferred.
MD
if "$TOOL" fix-gate --feature-dir "$F" --repo "$R" >/dev/null 2>&1; then
  bad "fix-gate should reject FIXED entry missing file:line citation"
else
  ok "fix-gate rejects FIXED entry missing exact file:line citation"
fi

# 12. fix-gate rejects DEFERRED without outputs/follow-ups.md record
rm -f "$F/outputs/follow-ups.md"
cat > "$F/outputs/fix-log.md" <<'MD'
# Fix Log
Test command: `python3 -c "import src.calc; src.calc.apply_discount(100, 10)"` (1 -> 2 passed)
- **F-1:** FIXED — restored upper bound at `src/calc.py:2`
- **F-2:** DEFERRED — minor docstring deferred
MD
if "$TOOL" fix-gate --feature-dir "$F" --repo "$R" >/dev/null 2>&1; then
  bad "fix-gate should reject DEFERRED finding missing from follow-ups.md"
else
  ok "fix-gate rejects DEFERRED finding not recorded in outputs/follow-ups.md"
fi

# 13. Apply fix + record DEFERRED + pass fix-gate --commit (including multi-line bullet join)
cat > "$F/outputs/follow-ups.md" <<'MD'
- F-2: minor docstring cleanup deferred.
MD
cat > "$F/outputs/fix-log.md" <<'MD'
# Fix Log
Test command: `python3 -c "import src.calc; src.calc.apply_discount(100, 10)"` (1 -> 2 passed)
- **F-1:** FIXED — restored upper bound at `src/calc.py:2`
  so percentages above 100 raise ValueError. Extra detail.
- **F-2:** DEFERRED — minor docstring deferred.
MD
cat > "$R/src/calc.py" <<'PY'
def apply_discount(total: int, pct: int) -> int:
    if pct < 0 or pct > 100:
        raise ValueError("bad pct")
    return total - (total * pct // 100)
PY

"$TOOL" fix-gate --feature-dir "$F" --repo "$R" --test-cmd 'python3 -c "import src.calc; src.calc.apply_discount(100, 10)"' --commit | grep -q "FIX-GATE: PASS" \
  && ok "fix-gate passes with test-cmd and commits fix cleanly" || bad "fix-gate --commit failed"
git -C "$R" log -1 --pretty=%B | grep -q "so percentages above 100 raise ValueError\." \
  && ok "fix-gate commit body joins wrapped bullets into complete sentences" || bad "commit body truncated multi-line bullet"

# 14. Next verify-tool prep auto-detects mode=reverify from fix-state.json
"$TOOL" prep --feature-dir "$F" --repo "$R" | grep -q "mode=reverify" \
  && ok "verify-tool prep auto-switches to mode=reverify after fix-gate --commit" || bad "prep did not auto-detect reverify"

# 15. verify-tool check in reverify mode requires Closure verdicts for fixed blocker F-1
cat > "$F/outputs/verify-report.md" <<'MD'
# Verification Report: Discount
Mode: reverify
Range: `pre..HEAD`
## Summary
Fixed F-1 cleanly.
## Requirement coverage
| REQ-1 | PASS | `src/calc.py:2` |
| REQ-2 | PASS | `src/calc.py:2` |
## Executed checks
- `python3 -c "import src.calc; src.calc.apply_discount(100, 10)"` -> exit 0
## Closure verdicts
- **F-1:** CLOSED (`src/calc.py:2`) — upper bound restored and tested.
## Findings
None found.
## Needs proof
None.
## Verdict
VERDICT: APPROVED
BLOCKERS: 0
MD
"$TOOL" check --feature-dir "$F" --repo "$R" | grep -q "verdict=APPROVED" \
  && ok "verify-tool check passes scoped reverify APPROVED report with Closure verdicts" || bad "reverify APPROVED report failed"

sed '/F-1:/d' "$F/outputs/verify-report.md" > "$F/outputs/verify-report.md.tmp"
mv "$F/outputs/verify-report.md.tmp" "$F/outputs/verify-report.md"
if "$TOOL" check --feature-dir "$F" --repo "$R" >/dev/null 2>&1; then
  bad "reverify check should reject missing Closure verdict for fixed blocker F-1"
else
  ok "verify-tool check rejects missing Closure verdict for fixed blocker F-1"
fi

# 16. Frontend auto-detection on React monorepo (frontend/package.json + playwright.config.ts)
RF="$TMP/react-repo"
mkdir -p "$RF/frontend/src/components" "$RF/docs/agora/ui/outputs"
cat > "$RF/frontend/package.json" <<'JSON'
{
  "name": "web",
  "dependencies": {"react": "^19.0.0", "react-dom": "^19.0.0"},
  "devDependencies": {"typescript": "^5.0.0", "@playwright/test": "^1.50.0"},
  "scripts": {"typecheck": "tsc --noEmit", "build": "vite build", "dev": "vite", "test:e2e": "playwright test"}
}
JSON
cat > "$RF/frontend/src/components/SaveForm.tsx" <<'TSX'
export function SaveForm() {
  return "<form>ok</form>";
}
TSX
git -C "$RF" init -q -b main
git -C "$RF" config user.email "t@example.com"
git -C "$RF" config user.name "Test"
git -C "$RF" add .
git -C "$RF" commit -q -m "base"
git -C "$RF" switch -q -c feat/ui-form
cat > "$RF/frontend/src/components/SaveForm.tsx" <<'TSX'
export function SaveForm() {
  return "<form><button>Save</button></form>";
}
TSX
git -C "$RF" add frontend/src/components/SaveForm.tsx
git -C "$RF" commit -q -m "add save button"

cat > "$RF/docs/agora/ui/outputs/requirement.md" <<'MD'
# Requirement: Save Form
## Done when
- REQ-1: Save button persists name across reload.
MD

META_REACT="$("$TOOL" prep --feature-dir "$RF/docs/agora/ui" --repo "$RF" --json)"
python3 - "$META_REACT" <<'PY' && ok "prep auto-detects React monorepo frontend surface + scripts + playwright" || bad "React frontend_surface mismatch"
import json, sys
fs = json.loads(sys.argv[1])["frontend_surface"]
assert fs["detected"] is True, fs
assert fs["framework"] == "react", fs
assert fs["package_dir"] == "frontend", fs
assert fs["typecheck_cmd"] == "npm run typecheck", fs
assert fs["build_cmd"] == "npm run build", fs
assert fs["e2e_cmd"] == "npm run test:e2e", fs
assert fs["has_playwright"] is True, fs
PY

# 17. Frontend honesty gate: APPROVED without browser check OR Not checked disclosure fails closed
cat > "$RF/docs/agora/ui/outputs/verify-report.md" <<'MD'
# Verification Report: Save Form
Mode: full
Range: `main..HEAD`
## Summary
Unit tests pass.
## Requirement coverage
| REQ-1 | PASS | `frontend/src/components/SaveForm.tsx:2` |
## Executed checks
- `npm test` -> exit 0 (1/1)
## Findings
None found.
## Needs proof
None.
## Verdict
VERDICT: APPROVED
BLOCKERS: 0
MD
if "$TOOL" check --feature-dir "$RF/docs/agora/ui" --repo "$RF" >/dev/null 2>&1; then
  bad "check should reject APPROVED React report with no browser check and no Not checked disclosure"
else
  ok "check rejects APPROVED frontend report with no browser check and no disclosure"
fi

# Adding explicit Not checked disclosure (e.g. fast profile) passes cleanly
sed 's/^None\.$/- Not checked: live browser render (fast profile)/' "$RF/docs/agora/ui/outputs/verify-report.md" > "$RF/docs/agora/ui/outputs/verify-report.md.tmp"
mv "$RF/docs/agora/ui/outputs/verify-report.md.tmp" "$RF/docs/agora/ui/outputs/verify-report.md"
"$TOOL" check --feature-dir "$RF/docs/agora/ui" --repo "$RF" | grep -q "verdict=APPROVED" \
  && ok "check passes APPROVED frontend report when Not checked browser gap is disclosed" || bad "disclosed frontend report failed"

# Adding real ui-probe execution with Needs proof: None passes cleanly
cat > "$RF/docs/agora/ui/outputs/verify-report.md" <<'MD'
# Verification Report: Save Form
Mode: full
Range: `main..HEAD`
## Summary
Verified live in headless Chrome.
## Requirement coverage
| REQ-1 | PASS | `frontend/src/components/SaveForm.tsx:2` |
## Executed checks
- `npm run typecheck && npm run build` -> exit 0
- `bin/ui-probe --url http://127.0.0.1:4173 --screenshot /tmp/save.png` -> exit 0 (0 console errors, 0 failed requests)
## Findings
None found.
## Needs proof
None.
## Verdict
VERDICT: APPROVED
BLOCKERS: 0
MD
"$TOOL" check --feature-dir "$RF/docs/agora/ui" --repo "$RF" | grep -q "verdict=APPROVED" \
  && ok "check passes APPROVED frontend report with real ui-probe browser check" || bad "browser-checked frontend report failed"

# 18. Frontend auto-detection on Vue + pnpm + vue-tsc + drive-<app> skill
RV="$TMP/vue-repo"
mkdir -p "$RV/src/views" "$RV/.claude/skills/drive-web" "$RV/docs/agora/settings/outputs"
touch "$RV/pnpm-lock.yaml" "$RV/tsconfig.json"
echo "# drive-web" > "$RV/.claude/skills/drive-web/SKILL.md"
cat > "$RV/package.json" <<'JSON'
{
  "name": "vue-app",
  "dependencies": {"vue": "^3.5.0"},
  "devDependencies": {"vue-tsc": "^2.0.0", "vite": "^6.0.0"},
  "scripts": {"build": "vite build", "dev": "vite"}
}
JSON
echo "<template><div>v1</div></template>" > "$RV/src/views/Settings.vue"
git -C "$RV" init -q -b main
git -C "$RV" config user.email "t@example.com"
git -C "$RV" config user.name "Test"
git -C "$RV" add .
git -C "$RV" commit -q -m "base"
git -C "$RV" switch -q -c feat/vue-settings
echo "<template><div>v2</div></template>" > "$RV/src/views/Settings.vue"
git -C "$RV" add src/views/Settings.vue
git -C "$RV" commit -q -m "update settings view"

META_VUE="$("$TOOL" prep --feature-dir "$RV/docs/agora/settings" --repo "$RV" --json)"
python3 - "$META_VUE" <<'PY' && ok "prep auto-detects Vue + pnpm + vue-tsc + drive-web skill" || bad "Vue frontend_surface mismatch"
import json, sys
fs = json.loads(sys.argv[1])["frontend_surface"]
assert fs["detected"] is True, fs
assert fs["framework"] == "vue", fs
assert fs["typecheck_cmd"] == "npx vue-tsc --noEmit", fs
assert fs["build_cmd"] == "pnpm run build", fs
assert fs["drive_skills"] == ["drive-web"], fs
PY

echo "PASS: $pass  FAIL: $fail"
[ "$fail" -eq 0 ]
