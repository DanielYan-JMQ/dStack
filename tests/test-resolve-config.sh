#!/usr/bin/env bash
#
# Unit test: bin/resolve-config — the 3-level config cascade.
#   task (docs/agora/<feature>/agora.json) > project (docs/agora/agora.project.json) > skill default
# No model calls.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RC="$HERE/../bin/resolve-config"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_cfg.XXXXXX")"
trap 'rm -rf "$T"' EXIT
FEAT="$T/docs/agora/feat"
mkdir -p "$FEAT"
PROJ="$T/docs/agora/agora.project.json"

ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }

task()    { printf '%s' "$1" > "$FEAT/agora.json"; }
project() { printf '%s' "$1" > "$PROJ"; }
val()     { "$RC" --feature-dir "$FEAT" 2>/dev/null | python3 -c "import json,sys;print(json.load(sys.stdin)['$1'])"; }
# Read the source column from --explain. Start only after the table's dashed separator so the
# "feature dir : ..." header cannot be mistaken for the `feature` row.
src()     { "$RC" --feature-dir "$FEAT" --explain 2>/dev/null \
              | awk -v k="$1" '/^-{5,} /{t=1;next} t && $1==k {print $NF}'; }

# is <key> <expected-value> <expected-source>
is() {
  local got_v got_s; got_v="$(val "$1")"; got_s="$(src "$1")"
  if [ "$got_v" = "$2" ] && [ "$got_s" = "$3" ]; then ok "$4"
  else fail "$4 — got value='$got_v' source='$got_s', wanted '$2'/'$3'"; fi
}

EMPTY_TASK='{"feature":"feat","stage":"requirements","agent_a_cmd":"","agent_b_cmd":"","agent_c_cmd":"","project_dir":"","repos":[],"project_rules_dir":"","git_base_ref":"","max_rounds":null}'

# --- built-in defaults are self-consistent ---
if "$RC" --defaults | python3 -c "
import json,sys
d=json.load(sys.stdin)
need={'agent_a_cmd','agent_b_cmd','agent_c_cmd','project_dir','repos','project_rules_dir','git_base_ref','max_rounds'}
assert need <= set(d), 'missing keys: %s' % (need - set(d))
assert 'claude' in d['agent_a_cmd'], 'default agent A must be a Claude variant'
assert d['agent_b_cmd'] != d['agent_c_cmd'], 'default reviewers B and C must differ (diversity)'
" 2>/dev/null; then ok "--defaults is valid and self-consistent"; else fail "--defaults invalid"; fi

# --- level 3: everything empty, no project file -> skill defaults ---
rm -f "$PROJ"; task "$EMPTY_TASK"
is agent_a_cmd       claude-opus-write  default "empty task + no project file -> skill default (agent A)"
is agent_b_cmd       codex              default "empty task + no project file -> skill default (agent B)"
is project_rules_dir docs/agora/context default "empty task + no project file -> skill default (rules dir)"
is max_rounds        5                  default "empty task + no project file -> skill default (max_rounds)"
is git_base_ref      main               default "empty task + no project file -> skill default (git_base_ref = main)"

# --- level 2: project fills in ---
project '{"agent_b_cmd":"claude-personal","agent_c_cmd":"antigravity","max_rounds":9,"project_rules_dir":"docs/rules"}'
is agent_b_cmd       claude-personal    project "project overrides skill default"
is max_rounds        9                  project "project overrides skill default (int)"
is project_rules_dir docs/rules         project "project overrides skill default (path)"
is agent_a_cmd       claude-opus-write  default "unset-in-project key still falls to skill default"

# --- level 1: task wins ---
task '{"feature":"feat","stage":"requirements","agent_b_cmd":"codex","max_rounds":2}'
is agent_b_cmd codex  task    "task overrides project"
is max_rounds  2      task    "task overrides project (int)"
is agent_c_cmd antigravity project "untouched key still resolves from project"

# --- 0 / false count as SET, not as "inherit" ---
task '{"feature":"feat","max_rounds":0}'
is max_rounds 0 task "max_rounds:0 is honoured as an override, not treated as unset"

# --- empty list inherits; non-empty overrides ---
project '{"repos":[{"label":"backend","path":"/srv/api","base_ref":"main"}]}'
task '{"feature":"feat","repos":[]}'
if [ "$(src repos)" = "project" ]; then ok "empty repos[] inherits from project"; else fail "empty repos[] should inherit (got $(src repos))"; fi
task '{"feature":"feat","repos":[{"label":"web","path":"/srv/web","base_ref":"dev"}]}'
if [ "$(src repos)" = "task" ]; then ok "non-empty repos[] overrides project"; else fail "non-empty repos[] should override"; fi

# --- task-only keys are never inherited from project ---
project '{"stage":"verify","feature":"WRONG","agent_b_cmd":"codex"}'
task '{"feature":"feat","stage":"requirements"}'
is stage   requirements task "stage is task-only (project value ignored)"
is feature feat         task "feature is task-only (project value ignored)"
if "$RC" --feature-dir "$FEAT" --explain | grep -q "ignored in project config"; then
  ok "project config's task-only keys are reported as ignored"
else fail "expected an 'ignored in project config' note"; fi

# --- repos[].base_ref: empty entries fall back to the RESOLVED git_base_ref; explicit ones kept ---
project '{"git_base_ref":"origin/UAT","repos":[{"label":"backend","path":"/srv/api","base_ref":""},{"label":"web","path":"/srv/web","base_ref":"develop"}]}'
task "$EMPTY_TASK"
"$RC" --feature-dir "$FEAT" 2>/dev/null | python3 -c "
import json,sys
d=json.load(sys.stdin)
assert d['repos'][0]['base_ref']=='origin/UAT', d['repos']
assert d['repos'][1]['base_ref']=='develop', d['repos']
" 2>/dev/null && ok "empty repos[].base_ref filled from resolved git_base_ref; explicit base_ref kept" \
             || fail "repos[].base_ref normalisation wrong"
# with nothing set anywhere, the fill uses the built-in default
project '{"repos":[{"label":"backend","path":"/srv/api"}]}'
"$RC" --feature-dir "$FEAT" 2>/dev/null | python3 -c "
import json,sys; assert json.load(sys.stdin)['repos'][0]['base_ref']=='main'
" 2>/dev/null && ok "repos[] entry with no base_ref key falls through to the built-in default" \
             || fail "missing base_ref key not filled"

# --- verify_cycles is a runtime counter: task-only, never inherited ---
project '{"verify_cycles":9,"agent_b_cmd":"codex"}'
task '{"feature":"feat","verify_cycles":1}'
is verify_cycles 1 task "verify_cycles is task-only (project value ignored)"

# --- suite: task-only key, present in resolved output when set on the feature ---
project '{"agent_b_cmd":"codex"}'
task '{"feature":"feat","suite":"sdd"}'
is suite sdd task "suite is task-only (set on feature -> present in resolved output)"

# --- suite set in project but not in the feature -> not inherited ---
project '{"suite":"sdd","agent_b_cmd":"codex"}'
task '{"feature":"feat"}'
if "$RC" --feature-dir "$FEAT" 2>/dev/null | python3 -c "
import json,sys
assert 'suite' not in json.load(sys.stdin)
" 2>/dev/null; then
  ok "suite set only in project config is not inherited"
else fail "suite should not be inherited from project-level config"; fi
if "$RC" --feature-dir "$FEAT" --explain | grep -q "ignored in project config (task-only keys): .*suite"; then
  ok "project config's suite key is reported as ignored"
else fail "expected suite in the 'ignored in project config' note"; fi

# --- --validate: agent A must resolve to a Claude variant ---
rm -f "$PROJ"; task "$EMPTY_TASK"
"$RC" --feature-dir "$FEAT" --validate >/dev/null 2>&1 \
  && ok "--validate passes when agent A resolves to a Claude preset" \
  || fail "--validate should pass for the default Claude agent A"

project '{"agent_a_cmd":"codex"}'
"$RC" --feature-dir "$FEAT" --validate >/dev/null 2>&1; got=$?
[ "$got" -eq 4 ] && ok "--validate rejects a non-Claude agent A inherited from project (exit 4)" \
                 || fail "--validate should exit 4 for non-Claude agent A, got $got"
# Capture stderr to a file first: the command exits 4, and `pipefail` would make a pipeline
# report that failure regardless of whether grep matched.
"$RC" --feature-dir "$FEAT" --validate 2>"$T/err.txt" >/dev/null
if grep -q "project level" "$T/err.txt"; then
  ok "validation error names the level that supplied the bad value"
else fail "validation error should name the offending level — stderr: $(cat "$T/err.txt")"; fi

# --- error handling ---
rm -f "$PROJ"
"$RC" --feature-dir "$T/docs/agora/nope" >/dev/null 2>&1; got=$?
[ "$got" -eq 2 ] && ok "missing feature agora.json exits 2" || fail "missing feature dir should exit 2, got $got"

task "$EMPTY_TASK"; printf '{ not json' > "$PROJ"
"$RC" --feature-dir "$FEAT" >/dev/null 2>&1; got=$?
[ "$got" -eq 2 ] && ok "malformed project config exits 2 (never silently ignored)" \
                 || fail "malformed project config should exit 2, got $got"

# --- --shell output is eval-able ---
rm -f "$PROJ"
eval "$("$RC" --feature-dir "$FEAT" --shell)"
[ "${AGENT_B_CMD:-}" = "codex" ] && ok "--shell output is eval-able (AGENT_B_CMD=$AGENT_B_CMD)" \
                                 || fail "--shell eval gave AGENT_B_CMD='${AGENT_B_CMD:-}'"

exit $rc
