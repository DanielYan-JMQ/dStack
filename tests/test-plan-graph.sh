#!/usr/bin/env bash
#
# Unit test: bin/plan-graph — file overlap and concurrency across implementation plans.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PG="$HERE/../bin/plan-graph"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_pg.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }

# plan <id> <file...>  (set $NOTIN before calling to add a '**Not in this plan:**' field;
# it applies only to that one invocation — see bash prefix-assignment scoping)
plan() {
  local id="$1"; shift
  { echo "# Plan $id: test"; echo
    if [ -n "${NOTIN:-}" ]; then echo "**Not in this plan:** $NOTIN"; echo; fi
    echo "#### Files to Create / Modify"
    echo "| File | Action | Key details |"; echo "|------|--------|-------------|"
    for f in "$@"; do echo "| \`$f\` | modify | x |"; done
    echo; echo "#### Hand-off to Next Plan"; echo "None."
  } > "${PLANDIR:-$T}/story-backend-implementation-plan-$id.md"
}

# Plan 0 is a pre-check with no files and must be ignored entirely.
{ echo "# Plan 0: Pre-implementation checks"; echo; echo "- [ ] branch cut"; } \
  > "$T/story-backend-implementation-plan-0.md"

plan 1 app/A.php shared/View.blade.php
plan 2 shared/View.blade.php app/B.php
plan 3 app/C.php                      # disjoint from 1 and 2
plan 4 shared/View.blade.php          # third owner -> pull-forward risk

out="$("$PG" --plans-dir "$T")"

echo "$out" | grep -q "plan 1 <-> plan 2" && ok "detects overlap between plans sharing a file" || fail "missed the 1<->2 overlap"
echo "$out" | grep -q "plan 1 <-> plan 3" && fail "reported overlap between disjoint plans" || ok "no false overlap for disjoint plans"
echo "$out" | grep -q "PULL-FORWARD RISK"  && ok "flags a file owned by 3+ plans" || fail "missed the pull-forward risk"
echo "$out" | grep -q "shared/View.blade.php — plans 1, 2, 4" && ok "names the hot file and its owners" || fail "hot file not named correctly"
echo "$out" | grep -qE "group 1: plan 1, plan 3" && ok "groups file-disjoint plans for parallel work" || fail "concurrency grouping wrong"
echo "$out" | grep -q "plan 0" && fail "Plan 0 (pre-check) must be excluded" || ok "Plan 0 is excluded (no code, no files)"

# JSON mode is machine-readable and consistent with the text report.
"$PG" --plans-dir "$T" --json | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert '0' not in d['plans'], 'plan 0 leaked in'
assert set(d['plans']['1']) == {'app/A.php','shared/View.blade.php'}, d['plans']['1']
assert any(o['a']=='1' and o['b']=='2' for o in d['overlaps']), 'missing 1<->2'
assert ['1','3'] in d['concurrency_groups'], d['concurrency_groups']
assert d['shared_files']['shared/View.blade.php'] == ['1','2','4']
" 2>/dev/null && ok "--json matches the text report" || fail "--json output wrong"

# Fully disjoint plans: everything parallel, no warnings.
T2="$(mktemp -d "${TMPDIR:-/tmp}/agora_pg2.XXXXXX")"; trap 'rm -rf "$T" "$T2"' EXIT
for i in 1 2 3; do
  { echo "#### Files to Create / Modify"; echo "| File | Action | Key details |"; echo "|---|---|---|"
    echo "| \`app/Only$i.php\` | create | x |"; } > "$T2/story-backend-implementation-plan-$i.md"
done
o2="$("$PG" --plans-dir "$T2")"
echo "$o2" | grep -q "No file overlap" && ok "reports cleanly when no plans overlap" || fail "should report no overlap"
echo "$o2" | grep -qE "group 1: plan 1, plan 2, plan 3" && ok "all-disjoint plans form one parallel group" || fail "should group all three"
echo "$o2" | grep -q "external mutable state" && ok "parallel groups carry the shared-state caveat" \
                                              || fail "missing shared-external-state caveat on parallel groups"

# A plan with no parsable Files table is called out rather than silently treated as empty.
T3="$(mktemp -d "${TMPDIR:-/tmp}/agora_pg3.XXXXXX")"; trap 'rm -rf "$T" "$T2" "$T3"' EXIT
echo "# Plan 1: vague" > "$T3/story-backend-implementation-plan-1.md"
"$PG" --plans-dir "$T3" | grep -q "underspecified" && ok "flags a plan with no Files table" || fail "should flag missing Files table"

"$PG" --plans-dir "$T/nope" >/dev/null 2>&1; [ $? -eq 2 ] && ok "missing dir exits 2" || fail "missing dir should exit 2"
"$PG" --plans-dir "$T3/.." >/dev/null 2>&1 || true

# --- SDD v2 filenames: task-N.md / task-fix-NN.md must parse identically to v1 plan filenames ---
T4="$(mktemp -d "${TMPDIR:-/tmp}/agora_pg4.XXXXXX")"; trap 'rm -rf "$T" "$T2" "$T3" "$T4"' EXIT

# task <id> <file...>  (SDD v2 naming: task-N.md / task-fix-NN.md; set $NOTIN before calling to
# add a '**Not in this task:**' field — scoped to that one invocation, see plan() above)
task() {
  local id="$1"; shift
  { echo "# Task $id: test"; echo
    if [ -n "${NOTIN:-}" ]; then echo "**Not in this task:** $NOTIN"; echo; fi
    echo "#### Files to Create / Modify"
    echo "| File | Action | Key details |"; echo "|------|--------|-------------|"
    for f in "$@"; do echo "| \`$f\` | modify | x |"; done
    echo; echo "#### Hand-off to Next Task"; echo "None."
  } > "${TASKDIR:-$T4}/task-$id.md"
}

# task-0 is a pre-check with no files and must be ignored entirely (same treatment as plan 0).
{ echo "# Task 0: Pre-implementation checks"; echo; echo "- [ ] branch cut"; } \
  > "$T4/task-0.md"

task 1 app/A.php shared/View.blade.php
task 2 shared/View.blade.php app/B.php
task fix-01 app/A.php

out4="$("$PG" --plans-dir "$T4")"

echo "$out4" | grep -q "plan 1 <-> plan 2" && ok "sdd: detects overlap between task-1.md and task-2.md" || fail "sdd: missed the 1<->2 overlap"
echo "$out4" | grep -q "plan 1 <-> plan fix-01" && ok "sdd: detects overlap between task-1.md and task-fix-01.md" || fail "sdd: missed the 1<->fix-01 overlap"
echo "$out4" | grep -q "plan 0" && fail "sdd: task-0.md (pre-check) must be excluded, same as plan 0" || ok "sdd: task-0.md is excluded (id-0 parity)"

"$PG" --plans-dir "$T4" --json | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert '0' not in d['plans'], 'task-0 leaked in'
assert set(d['plans'].keys()) == {'1','2','fix-01'}, d['plans'].keys()
assert set(d['plans']['1']) == {'app/A.php','shared/View.blade.php'}, d['plans']['1']
assert any(o['a']=='1' and o['b']=='2' for o in d['overlaps']), 'missing 1<->2'
assert any(o['a']=='1' and o['b']=='fix-01' for o in d['overlaps']), 'missing 1<->fix-01'
" 2>/dev/null && ok "sdd: --json matches the text report for task-N.md / task-fix-NN.md" || fail "sdd: --json output wrong for task filenames"

# Negative guard: a prefixed filename like subtask-1.md must NOT be picked up as a task file —
# the filename must BE task-... at the start of the basename, not merely end with it.
T5="$(mktemp -d "${TMPDIR:-/tmp}/agora_pg5.XXXXXX")"; trap 'rm -rf "$T" "$T2" "$T3" "$T4" "$T5"' EXIT
task5() {
  { echo "#### Files to Create / Modify"; echo "| File | Action | Key details |"; echo "|---|---|---|"
    echo "| \`$2\` | modify | x |"; } > "$T5/$1"
}
task5 "task-1.md" "app/Real.php"
task5 "subtask-2.md" "app/Fake.php"

out5="$("$PG" --plans-dir "$T5")"
echo "$out5" | grep -q "app/Real.php" && ok "sdd: legitimate task-1.md is still parsed" || fail "sdd: task-1.md should be parsed"
echo "$out5" | grep -q "app/Fake.php" && fail "sdd: subtask-2.md (prefixed name) must NOT be picked up" || ok "sdd: subtask-2.md is correctly ignored"

"$PG" --plans-dir "$T5" --json | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert set(d['plans'].keys()) == {'1'}, d['plans'].keys()
" 2>/dev/null && ok "sdd: only the real task file is counted, prefixed name excluded" || fail "sdd: prefixed-name file leaked into plans"

# --- --strict: gate on declared/undeclared file-overlap ('**Not in this task/plan:**') ---

# (a) Overlap declared on BOTH sides -> --strict exits 0, output marks it declared.
T6="$(mktemp -d "${TMPDIR:-/tmp}/agora_pg6.XXXXXX")"; trap 'rm -rf "$T" "$T2" "$T3" "$T4" "$T5" "$T6"' EXIT
TASKDIR="$T6"
NOTIN="shared/Config.php is also edited by Task 2, which adds validation." task 1 app/A.php shared/Config.php
NOTIN="shared/Config.php is also edited by Task 1, which adds the base schema." task 2 shared/Config.php app/B.php
unset TASKDIR

out6="$("$PG" --plans-dir "$T6" --strict)"; rc6=$?
[ "$rc6" -eq 0 ] && ok "declared overlap on both sides: --strict exits 0" || fail "declared overlap should exit 0 under --strict (got $rc6)"
echo "$out6" | grep -q "DECLARED.*shared/Config.php" && ok "--strict output marks the declared overlap" || fail "--strict output should mark shared/Config.php declared"

# (b) Overlap declared on only ONE side -> --strict exits 3, names the omitting task.
T7="$(mktemp -d "${TMPDIR:-/tmp}/agora_pg7.XXXXXX")"; trap 'rm -rf "$T" "$T2" "$T3" "$T4" "$T5" "$T6" "$T7"' EXIT
TASKDIR="$T7"
NOTIN="shared/Config.php is also edited by Task 2." task 1 app/A.php shared/Config.php
task 2 shared/Config.php app/B.php   # Task 2 omits the declaration
unset TASKDIR

out7="$("$PG" --plans-dir "$T7" --strict)"; rc7=$?
[ "$rc7" -eq 3 ] && ok "overlap declared on only one side: --strict exits 3" || fail "one-sided declaration should exit 3 under --strict (got $rc7)"
echo "$out7" | grep -q "UNDECLARED.*shared/Config.php" && ok "--strict output flags the undeclared overlap" || fail "--strict output should flag shared/Config.php undeclared"
echo "$out7" | grep -qE "UNDECLARED.*shared/Config.php.*plan 2|not named in:.*plan 2" && ok "--strict output names the omitting task (task 2)" || fail "--strict output should name task 2 as omitting the declaration"

# (c) A task with an unparseable/missing Files table -> --strict exits 3 (reuses T3's vague plan).
"$PG" --plans-dir "$T3" --strict >/dev/null 2>&1; rc3s=$?
[ "$rc3s" -eq 3 ] && ok "--strict exits 3 for an unparseable/missing Files table" || fail "--strict should exit 3 for an unparseable Files table (got $rc3s)"

# (d) Same fixtures WITHOUT --strict: exit 0, existing-style output, no --strict-only content.
out6ns="$("$PG" --plans-dir "$T6")"; rc6ns=$?
[ "$rc6ns" -eq 0 ] && ok "declared-overlap fixture without --strict still exits 0 (back-compat)" || fail "non-strict run should exit 0 regardless of declarations (got $rc6ns)"
echo "$out6ns" | grep -q "plan 1 <-> plan 2" && ok "non-strict output still reports the overlap in existing style" || fail "non-strict output should still list the plan 1<->2 overlap"
echo "$out6ns" | grep -q "DECLARED" && fail "non-strict output must not include --strict-only content" || ok "non-strict output (T6) carries no --strict-only content"

out7ns="$("$PG" --plans-dir "$T7")"; rc7ns=$?
[ "$rc7ns" -eq 0 ] && ok "undeclared-overlap fixture without --strict still exits 0 (back-compat)" || fail "non-strict run should exit 0 even with an undeclared overlap (got $rc7ns)"
echo "$out7ns" | grep -q "UNDECLARED" && fail "non-strict output must not include --strict-only content" || ok "non-strict output (T7) carries no --strict-only content"

"$PG" --plans-dir "$T3" >/dev/null 2>&1; rc3ns=$?
[ "$rc3ns" -eq 0 ] && ok "unparseable-Files fixture without --strict still exits 0 (back-compat)" || fail "non-strict run should exit 0 for an unparseable Files table (got $rc3ns)"

# (e) --strict --json: asserts the exit code and a new field ('undeclared').
json7="$("$PG" --plans-dir "$T7" --json --strict)"; rc7j=$?
[ "$rc7j" -eq 3 ] && ok "--strict --json exits 3 for an undeclared overlap" || fail "--strict --json should exit 3 for an undeclared overlap (got $rc7j)"
echo "$json7" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert 'shared/Config.php' in d['undeclared'], d.get('undeclared')
assert '2' in d['undeclared']['shared/Config.php'], d['undeclared']['shared/Config.php']
" 2>/dev/null && ok "--strict --json adds the 'undeclared' field naming the omitting task" || fail "--strict --json missing/incorrect 'undeclared' field"

# Non-strict --json is unchanged: no strict-only keys leak in.
json6ns="$("$PG" --plans-dir "$T6" --json)"
echo "$json6ns" | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert 'undeclared' not in d and 'shared_declared' not in d and 'underspecified' not in d, d.keys()
" 2>/dev/null && ok "non-strict --json carries no --strict-only keys" || fail "non-strict --json should not include strict-only keys"

# --- --strict: declarations must be DELIMITED and (for bare basenames) UNAMBIGUOUS ---

# (a) A field mentions a LONGER filename that merely ends the same way (LegacyConfig.php) — this
# must NOT satisfy a declaration for the shared file app/Config.php (a plain substring match would
# wrongly accept it).
T8="$(mktemp -d "${TMPDIR:-/tmp}/agora_pg8.XXXXXX")"; trap 'rm -rf "$T" "$T2" "$T3" "$T4" "$T5" "$T6" "$T7" "$T8"' EXIT
TASKDIR="$T8"
NOTIN="app/Config.php is also edited by Task 2." task 1 app/A.php app/Config.php
NOTIN="LegacyConfig.php compatibility is preserved for now." task 2 app/Config.php app/B.php
unset TASKDIR

out8="$("$PG" --plans-dir "$T8" --strict)"; rc8=$?
[ "$rc8" -eq 3 ] && ok "a longer filename (LegacyConfig.php) does not falsely declare Config.php" || fail "LegacyConfig.php mention should NOT declare app/Config.php (got exit $rc8)"
echo "$out8" | grep -q "UNDECLARED.*app/Config.php" && ok "--strict output flags app/Config.php as undeclared despite the LegacyConfig.php mention" || fail "--strict output should flag app/Config.php undeclared"

# (b) A backticked BARE basename, unique among the shared files under analysis, still declares.
T9="$(mktemp -d "${TMPDIR:-/tmp}/agora_pg9.XXXXXX")"; trap 'rm -rf "$T" "$T2" "$T3" "$T4" "$T5" "$T6" "$T7" "$T8" "$T9"' EXIT
TASKDIR="$T9"
NOTIN="\`Widget.php\` is also edited by Task 2." task 1 app/A.php app/Widget.php
NOTIN="\`Widget.php\` is also edited by Task 1." task 2 app/Widget.php app/B.php
unset TASKDIR

out9="$("$PG" --plans-dir "$T9" --strict)"; rc9=$?
[ "$rc9" -eq 0 ] && ok "a unique, delimited bare basename still declares the shared file" || fail "unique backticked basename should declare app/Widget.php (got exit $rc9)"
echo "$out9" | grep -q "DECLARED.*app/Widget.php" && ok "--strict output marks app/Widget.php declared" || fail "--strict output should mark app/Widget.php declared"

# (c) Two DISTINCT shared files share the same basename (src/A/Config.php, src/B/Config.php).
# Bare "Config.php" mentions alone are ambiguous and must declare NEITHER.
T10="$(mktemp -d "${TMPDIR:-/tmp}/agora_pg10.XXXXXX")"; trap 'rm -rf "$T" "$T2" "$T3" "$T4" "$T5" "$T6" "$T7" "$T8" "$T9" "$T10"' EXIT
TASKDIR="$T10"
NOTIN="Config.php is also edited by Task 2 and Task 3." task 1 src/A/Config.php src/B/Config.php
NOTIN="Config.php is also edited by Task 1." task 2 src/A/Config.php
NOTIN="Config.php is also edited by Task 1." task 3 src/B/Config.php
unset TASKDIR

out10="$("$PG" --plans-dir "$T10" --strict)"; rc10=$?
[ "$rc10" -eq 3 ] && ok "ambiguous bare basename (two shared Config.php paths) declares neither: --strict exits 3" || fail "ambiguous bare-basename fixture should exit 3 under --strict (got $rc10)"
echo "$out10" | grep -q "UNDECLARED.*src/A/Config.php" && ok "--strict flags src/A/Config.php undeclared (ambiguous basename)" || fail "--strict should flag src/A/Config.php undeclared"
echo "$out10" | grep -q "UNDECLARED.*src/B/Config.php" && ok "--strict flags src/B/Config.php undeclared (ambiguous basename)" || fail "--strict should flag src/B/Config.php undeclared"

# Same fixture, but every field spells out the FULL path instead of the ambiguous bare basename ->
# unambiguous, --strict exits 0.
T11="$(mktemp -d "${TMPDIR:-/tmp}/agora_pg11.XXXXXX")"; trap 'rm -rf "$T" "$T2" "$T3" "$T4" "$T5" "$T6" "$T7" "$T8" "$T9" "$T10" "$T11"' EXIT
TASKDIR="$T11"
NOTIN="src/A/Config.php is also edited by Task 2; src/B/Config.php is also edited by Task 3." task 1 src/A/Config.php src/B/Config.php
NOTIN="src/A/Config.php is also edited by Task 1." task 2 src/A/Config.php
NOTIN="src/B/Config.php is also edited by Task 1." task 3 src/B/Config.php
unset TASKDIR

out11="$("$PG" --plans-dir "$T11" --strict)"; rc11=$?
[ "$rc11" -eq 0 ] && ok "full paths disambiguate the same-basename overlap: --strict exits 0" || fail "full-path fixture should exit 0 under --strict (got $rc11)"
echo "$out11" | grep -q "DECLARED.*src/A/Config.php" && ok "--strict marks src/A/Config.php declared via full path" || fail "--strict should mark src/A/Config.php declared"
echo "$out11" | grep -q "DECLARED.*src/B/Config.php" && ok "--strict marks src/B/Config.php declared via full path" || fail "--strict should mark src/B/Config.php declared"


# The 'Not in this ...' field keeps a bullet list that follows it, even after one blank line
# (PROJ-316: a second "Shared files" bullet was dropped, so --strict called the file undeclared).
NB="$(mktemp -d)"; cat > "$NB/task-1.md" <<'MD'
**Not in this task:** the UI.

- Shared files: `app/A.php` (also task-2)
- Shared files: `app/B.php` (also task-3)

Unrelated paragraph that names app/C.php.

#### Tests & Verification
MD
got="$(python3 -c "
from importlib.machinery import SourceFileLoader
pg = SourceFileLoader('pg', '$HERE/../bin/plan-graph').load_module()
print(pg.parse_not_in_field('$NB/task-1.md'))")"
case "$got" in *app/A.php*app/B.php*) ok "a bullet list after the Not-in field is part of it" ;; *) fail "bullets dropped: $got" ;; esac
case "$got" in *app/C.php*) fail "a later paragraph leaked into the field: $got" ;; *) ok "the field stops at the next plain paragraph" ;; esac
rm -rf "$NB"

# Optional task-level Depends on & Shared state constrain concurrency_groups (while keeping
# existing plans without those fields unchanged).
T12="$(mktemp -d "${TMPDIR:-/tmp}/agora_pg12.XXXXXX")"
cat > "$T12/task-1.md" <<'MD'
# Task 1: Base
**Depends on:** none
**Shared state:** none

#### Files to Create / Modify
| File | Action | Notes |
|---|---|---|
| `src/base.py` | Create | x |
MD
cat > "$T12/task-2.md" <<'MD'
# Task 2: Consumer
**Depends on:** task-1
**Shared state:** none

#### Files to Create / Modify
| File | Action | Notes |
|---|---|---|
| `src/consumer.py` | Create | x |
MD
cat > "$T12/task-3.md" <<'MD'
# Task 3: Sibling pure
**Depends on:** none
**Shared state:** none

#### Files to Create / Modify
| File | Action | Notes |
|---|---|---|
| `src/sibling.py` | Create | x |
MD
cat > "$T12/task-4.md" <<'MD'
# Task 4: DB integration
**Depends on:** none
**Shared state:** db

#### Files to Create / Modify
| File | Action | Notes |
|---|---|---|
| `src/db_int.py` | Create | x |
MD
"$PG" --plans-dir "$T12" --strict --json | python3 -c "
import json, sys
d = json.load(sys.stdin)
g = d['concurrency_groups']
pos = {p: i for i, grp in enumerate(g) for p in grp}
assert pos['2'] > pos['1'], f'dep not honored: {g}'
assert pos['1'] == pos['3'], f'independent pure tasks should group: {g}'
assert len(g[pos['4']]) == 1, f'shared_state=db task must be serialized alone: {g}'
" && ok "sdd: Depends on and Shared state constrain concurrency_groups" \
  || fail "sdd: Depends on / Shared state grouping wrong"

# Invalid Shared state (none, redis) and self-dependency both fail --strict with DAG errors (C-2, C-6).
cat > "$T12/task-5.md" <<'MD'
# Task 5: Bad state and self dep
**Depends on:** task-5
**Shared state:** none, redis

#### Files to Create / Modify
| File | Action | Notes |
|---|---|---|
| `src/bad.py` | Create | x |
MD
out12="$("$PG" --plans-dir "$T12" --strict)"; rc12=$?
[ "$rc12" -eq 3 ] && echo "$out12" | grep -q "SELF DEPENDENCY" \
  && echo "$out12" | grep -q "INVALID SHARED STATE" \
  && echo "$out12" | grep -q "DAG errors" \
  && ok "sdd: invalid Shared state (none, redis) and self-dependency fail --strict with DAG errors" \
  || fail "sdd: invalid state/self-dep not caught ($rc12): $out12"
rm -rf "$T12"

exit $rc
