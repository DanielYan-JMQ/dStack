#!/usr/bin/env bash
#
# Unit test: bin/prd-state — step and story progress for /eureka:prd-implement.
# Fixture DAG (tests/fixtures/prd/feature/outputs/plan):
#   ST-1 ← none · ST-2 ← 1 · ST-3 ← 1 · ST-4 ← 2 · ST-5 ← 3,4 · ST-6 ← 1 · ST-7 ← 6 (contract-only)
#   S-1 delivered by ST-2, ST-4 · S-2 by ST-1, ST-3, ST-5 · S-3 by ST-6, ST-7
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PS="$HERE/../bin/prd-state"
FX="$HERE/fixtures/prd/feature"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_state.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }
cp -R "$FX" "$T/f"; F="$T/f"

n="$("$PS" --feature-dir "$F" next)"; code=$?
[ $code -eq 0 ] && [ "$n" = "ST-1" ] && ok "next is ST-1 on a fresh plan (lowest ready id)" || fail "fresh next: '$n' exit $code"
all="$("$PS" --feature-dir "$F" next --all)"
[ "$all" = "ST-1 ST-7" ] && ok "next --all = ST-1 ST-7 (a contract-only dep does not block ST-7)" || fail "ready set: '$all'"

"$PS" --feature-dir "$F" start ST-4 >/dev/null 2>&1; code=$?
[ $code -eq 3 ] && ok "start ST-4 before its dependency ST-2 is refused (exit 3)" || fail "start with unmet deps exit $code"

"$PS" --feature-dir "$F" start ST-1 >/dev/null || fail "start ST-1 failed"
n="$("$PS" --feature-dir "$F" next)"
[ "$n" = "ST-1" ] && ok "an in-progress step is returned by next (resume after an interrupted run)" || fail "resume next: '$n'"

out="$("$PS" --feature-dir "$F" done ST-1 --commit backend:abc1234)"; code=$?
[ $code -eq 0 ] && ok "done ST-1 records (exit 0)" || fail "done ST-1 exit $code"
python3 -c "import json;d=json.load(open('$F/outputs/progress.json'));s=d['steps']['1'];assert s['status']=='done' and s['commits']==['backend:abc1234'], s" 2>/dev/null \
  && ok "progress.json records status and the commit" || fail "progress.json wrong"
n="$("$PS" --feature-dir "$F" next)"
[ "$n" = "ST-2" ] && ok "after ST-1, next is ST-2" || fail "next after ST-1: '$n'"

"$PS" --feature-dir "$F" done ST-2 >/dev/null 2>&1; code=$?
[ $code -eq 3 ] && ok "done on a step that was never started is refused" || fail "done-without-start exit $code"

for s in 2; do "$PS" --feature-dir "$F" start ST-$s >/dev/null; "$PS" --feature-dir "$F" done ST-$s --commit backend:b$s >/dev/null; done
"$PS" --feature-dir "$F" start ST-4 >/dev/null || fail "start ST-4 after ST-2 failed"
out="$("$PS" --feature-dir "$F" done ST-4 --commit frontend:f4)"
echo "$out" | grep -q 'STORY READY: S-1' && ok "the last step of S-1 reports S-1 ready for its story check" || fail "S-1 not reported: $out"
echo "$out" | grep -q 'S-2' && fail "S-2 reported early (ST-3, ST-5 not done)" || ok "S-2 is not reported early"

"$PS" --feature-dir "$F" story-checked S-1 --result met >/dev/null || fail "story-checked failed"
st="$("$PS" --feature-dir "$F" status)"
echo "$st" | grep -qE 'S-1 .*checked: met' && ok "status shows S-1 checked: met" || fail "status story line wrong: $(echo "$st" | grep S-1)"
echo "$st" | grep -qE 'ST-4 +frontend +done' && ok "status table shows ST-4 done in frontend" || fail "status step row wrong"
echo "$st" | grep -q 'ready: ST-3, ST-6, ST-7' && ok "status lists the ready steps" || fail "status ready line wrong: $(echo "$st" | grep ready)"

# stuck: a step that did not converge blocks its dependants
"$PS" --feature-dir "$F" start ST-3 >/dev/null
"$PS" --feature-dir "$F" stuck ST-3 --reason "no agreement after 5 rounds" >/dev/null || fail "stuck failed"
all="$("$PS" --feature-dir "$F" next --all)"
[ "$all" = "ST-6 ST-7" ] && ok "ST-5 is not ready while ST-3 is stuck" || fail "ready with stuck ST-3: '$all'"
for s in 6 7; do "$PS" --feature-dir "$F" start ST-$s >/dev/null; "$PS" --feature-dir "$F" done ST-$s >/dev/null; done
n="$("$PS" --feature-dir "$F" next 2>&1)"; code=$?
[ $code -eq 4 ] && echo "$n" | grep -q 'ST-3' && ok "only work behind a stuck step left → exit 4, names ST-3" || fail "blocked exit $code: $n"
"$PS" --feature-dir "$F" start ST-3 >/dev/null 2>&1; code=$?
[ $code -eq 3 ] && ok "restarting a stuck step needs --force" || fail "stuck restart exit $code"
"$PS" --feature-dir "$F" start ST-3 --force >/dev/null || fail "start --force failed"
"$PS" --feature-dir "$F" done ST-3 >/dev/null
"$PS" --feature-dir "$F" start ST-5 >/dev/null; out="$("$PS" --feature-dir "$F" done ST-5)"
echo "$out" | grep -q 'STORY READY: S-2' && ok "S-2 ready after ST-5" || fail "S-2 not reported: $out"
n="$("$PS" --feature-dir "$F" next)"; code=$?
[ $code -eq 5 ] && ok "all steps done → next exits 5" || fail "all-done exit $code ($n)"

# fix steps are outside the default set until they exist, then they are next
cat > "$F/outputs/plan/step-fix-1.md" <<'EOF'
### Step fix-1: Close finding V-2

**Repo:** backend
**Depends on:** None
**Delivers:** S-2.AC-2
**Implements:** none
**Consumes:** none
**Not in this step:** none

#### Files to Create / Modify
| File | Action | Key details |
|------|--------|-------------|
| `app/Http/Controllers/Api/CandidateInviteController.php` | modify | x |
EOF
n="$("$PS" --feature-dir "$F" next)"
[ "$n" = "ST-fix-1" ] && ok "a new fix step becomes next" || fail "fix step next: '$n'"

"$PS" --feature-dir "$T/nope" status >/dev/null 2>&1; code=$?
[ $code -eq 2 ] && ok "missing feature dir exits 2" || fail "missing dir exit $code"

exit $rc
