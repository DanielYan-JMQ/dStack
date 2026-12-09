#!/usr/bin/env bash
#
# Unit test: bin/prd-trace — traceability gates for the prd suite, run BEFORE any model review.
# stories: every live PRD requirement is covered; every story cites real PRD ids and has 2..8 AC.
# plan:    every story AC is delivered by a step; every contract item is implemented by a step in
#          its OWNER repo; every consumer step depends on the owner step (backend-first), unless
#          the edge is marked (contract-only).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PT="$HERE/../bin/prd-trace"
FX="$HERE/fixtures/prd/feature"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_trace.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }
fresh() { rm -rf "$T/f"; cp -R "$FX" "$T/f"; }
# sub <file> <python-regex> <replacement>  (in-place, first match)
sub() { python3 - "$1" "$2" "$3" <<'PY'
import re, sys
p, a, b = sys.argv[1:4]
s = open(p).read(); n = re.sub(a, b, s, count=1, flags=re.M)
assert n != s, "pattern not found: " + a
open(p, "w").write(n)
PY
}

fresh
"$PT" --feature-dir "$T/f" --check stories >/dev/null; code=$?
[ $code -eq 0 ] && ok "fixture passes --check stories" || fail "fixture stories exit $code: $("$PT" --feature-dir "$T/f" --check stories)"
"$PT" --feature-dir "$T/f" --check plan >/dev/null; code=$?
[ $code -eq 0 ] && ok "fixture passes --check plan" || fail "fixture plan exit $code: $("$PT" --feature-dir "$T/f" --check plan)"

# --- stories ---
fresh; sub "$T/f/outputs/stories/S-2.md" '^\*\*Covers:\*\* PRD-2$' '**Covers:** PRD-1'
out="$("$PT" --feature-dir "$T/f" --check stories)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'UNCOVERED: PRD-2' && ok "a PRD requirement no story covers fails" || fail "uncovered PRD-2 not caught (exit $code)"

fresh; sub "$T/f/outputs/stories/S-3.md" '^\*\*Covers:\*\* PRD-3$' '**Covers:** PRD-3, PRD-9'
out="$("$PT" --feature-dir "$T/f" --check stories)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'UNKNOWN: S-3 covers PRD-9' && ok "a story citing an unknown PRD id fails" || fail "unknown PRD-9 not caught (exit $code)"

fresh; sub "$T/f/outputs/stories/S-3.md" '^- AC-2:.*$' ''
out="$("$PT" --feature-dir "$T/f" --check stories)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'AC COUNT: S-3 has 1' && ok "a story with 1 AC fails (min 2)" || fail "1-AC story not caught (exit $code)"

fresh; sub "$T/f/outputs/stories/S-1.md" '^\*\*Covers:\*\* PRD-1$' '**Covers:** PRD-1, PRD-4'
out="$("$PT" --feature-dir "$T/f" --check stories)"; code=$?
echo "$out" | grep -q 'WARNING: S-1 covers withdrawn PRD-4' && ok "covering a withdrawn requirement is warned" || fail "withdrawn cover not warned"

# --- plan ---
fresh; sub "$T/f/outputs/plan/step-6.md" '^\*\*Delivers:\*\* S-3.AC-1, S-3.AC-2$' '**Delivers:** S-3.AC-1'
sub "$T/f/outputs/plan/step-7.md" '^\*\*Delivers:\*\* S-3.AC-1, S-3.AC-2$' '**Delivers:** S-3.AC-1'
out="$("$PT" --feature-dir "$T/f" --check plan)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'UNDELIVERED: S-3.AC-2' && ok "a story AC no step delivers fails" || fail "undelivered S-3.AC-2 not caught (exit $code)"
printf '\n## Not delivered by code\n- S-3.AC-2 — expiry copy is verified manually by QA\n' > "$T/f/outputs/plan/plan.md"
"$PT" --feature-dir "$T/f" --check plan >/dev/null; code=$?
[ $code -eq 0 ] && ok "an AC listed under 'Not delivered by code' is exempt" || fail "exemption not honoured (exit $code)"

fresh; sub "$T/f/outputs/plan/step-5.md" '^\*\*Depends on:\*\* ST-3, ST-4$' '**Depends on:** ST-4'
out="$("$PT" --feature-dir "$T/f" --check plan)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'BACKEND-FIRST: ST-5 consumes API-2' && ok "a consumer step without a path to the owner step fails" || fail "missing owner dependency not caught (exit $code): $out"

fresh; sub "$T/f/outputs/plan/step-7.md" '^\*\*Depends on:\*\* ST-6 \(contract-only\)$' '**Depends on:** None'
out="$("$PT" --feature-dir "$T/f" --check plan)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'BACKEND-FIRST: ST-7 consumes API-3' && ok "removing the contract-only edge fails too (no edge at all)" || fail "no-edge consumer not caught (exit $code)"

fresh
out="$("$PT" --feature-dir "$T/f" --check plan)"
echo "$out" | grep -q 'contract-only: ST-7 consumes API-3' && ok "a contract-only consumer passes and is reported" || fail "contract-only consumer not reported: $out"

fresh; sub "$T/f/outputs/plan/step-4.md" '^\*\*Consumes:\*\* API-1$' '**Consumes:** API-9'
out="$("$PT" --feature-dir "$T/f" --check plan)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'UNKNOWN: ST-4 consumes API-9' && ok "an unknown contract id fails" || fail "unknown API-9 not caught (exit $code)"

fresh; sub "$T/f/outputs/plan/step-3.md" '^\*\*Implements:\*\* API-2, EV-1$' '**Implements:** EV-1'
out="$("$PT" --feature-dir "$T/f" --check plan)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'UNIMPLEMENTED: API-2' && ok "a contract item no step implements fails" || fail "unimplemented API-2 not caught (exit $code)"

fresh; sub "$T/f/outputs/plan/step-6.md" '^\*\*Repo:\*\* backend$' '**Repo:** frontend'
out="$("$PT" --feature-dir "$T/f" --check plan)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'WRONG OWNER: API-3' && ok "a contract item implemented outside its owner repo fails" || fail "wrong-owner API-3 not caught (exit $code)"

fresh; sub "$T/f/outputs/plan/step-1.md" '^\*\*Delivers:\*\* S-2.AC-2$' '**Delivers:** S-2.AC-7'
out="$("$PT" --feature-dir "$T/f" --check plan)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'UNKNOWN: ST-1 delivers S-2.AC-7' && ok "delivering an AC that does not exist fails" || fail "unknown AC not caught (exit $code)"

# a consumer label followed by a note in parentheses is still just the label
fresh
python3 - "$T/f/outputs/edd.md" <<'PYX'
import sys
p=sys.argv[1]; s=open(p).read()
s=s.replace("#### API-3: GET /api/invites/{token}\n**Owner:** backend · **Consumers:** frontend",
            "#### API-3: GET /api/invites/{token}\n**Owner:** backend · **Consumers:** frontend (the public landing page)", 1)
open(p,"w").write(s)
PYX
grep -q 'frontend (the public landing page)' "$T/f/outputs/edd.md" || fail "test setup: consumer note not inserted"
out="$("$PT" --feature-dir "$T/f" --check plan)"
echo "$out" | grep -q 'WARNING: ST-7' && fail "a consumer note in parentheses produced a false warning: $out" || ok "'Consumers: frontend (note)' reads as the label frontend"

# --- matrix ---
fresh
m="$("$PT" --feature-dir "$T/f" --matrix)"
echo "$m" | grep -qE '^\| PRD-2 \| S-2 \| S-2.AC-2 \| ST-1, ST-3, ST-5 \|' && ok "--matrix prints PRD → story → AC → steps rows" || fail "matrix row wrong: $(echo "$m" | grep S-2.AC-2)"
echo "$m" | grep -q 'PRD-4' && echo "$m" | grep -q 'withdrawn' && ok "--matrix shows the withdrawn requirement" || fail "matrix missing PRD-4 withdrawn"

# --- tests: every live story AC is named (S-N.AC-M) in a test file of some repo, or is manual ---
fresh
mkdir -p "$T/api/tests/Feature" "$T/web/src/pages/__tests__" "$T/web/src/lib"
cat > "$T/api/tests/Feature/InvitePreviewTest.php" <<'EOF'
<?php
/** @covers S-1.AC-2, S-1.AC-3 */
class InvitePreviewTest { public function test_s1_ac2_invalid_email_is_marked() {} }
EOF
printf "it('S-1.AC-1 shows one line per row', () => {});\nit('S-2.AC-1 S-2.AC-2 S-2.AC-3 S-3.AC-1', () => {});\n" > "$T/web/src/pages/__tests__/BulkInvite.test.tsx"
printf "// S-3.AC-2 mentioned in app code, not a test\n" > "$T/web/src/lib/notes.ts"
out="$("$PT" --feature-dir "$T/f" --check tests --repo backend="$T/api" --repo frontend="$T/web")"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'UNTESTED: S-3.AC-2' && ok "an AC named only in app code (not a test) is UNTESTED" || fail "untested AC not caught (exit $code): $out"
echo "$out" | grep -q 'UNTESTED: S-1.AC-2' && fail "S-1.AC-2 is in a PHP test docblock but was reported" || ok "an AC in a PHP test docblock counts"
echo "$out" | grep -qE 'S-1.AC-1 .*frontend:src/pages/__tests__/BulkInvite.test.tsx:1' && ok "the evidence names repo:file:line" || fail "evidence line missing: $out"
mkdir -p "$T/f/outputs/story_checks"
printf '| AC | Status | Evidence |\n|---|---|---|\n| S-3.AC-2 | MANUAL | QA opens a 15-day-old link |\n' > "$T/f/outputs/story_checks/S-3.md"
"$PT" --feature-dir "$T/f" --check tests --repo backend="$T/api" --repo frontend="$T/web" >/dev/null; code=$?
[ $code -eq 0 ] && ok "an AC marked MANUAL in its story check is exempt" || fail "MANUAL exemption not honoured (exit $code)"

"$PT" --feature-dir "$T/nope" --check plan >/dev/null 2>&1; code=$?
[ $code -eq 2 ] && ok "missing feature dir exits 2" || fail "missing dir exit $code"

exit $rc
