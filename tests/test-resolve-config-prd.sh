#!/usr/bin/env bash
#
# Unit test: bin/resolve-config — the prd suite additions.
#   * prd-only defaults (commit_mode, feature_branch, jira, confluence, stages) appear ONLY for
#     "suite": "prd", so SDD / classic features see no new keys;
#   * dict keys (jira, confluence) merge per sub-key across levels;
#   * --stage NAME applies the `stages` override map (task > project) and names its source;
#   * --validate rejects a bad commit_mode and a stage override that makes agent A non-Claude.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RC="$HERE/../bin/resolve-config"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_cfgp.XXXXXX")"; trap 'rm -rf "$T"' EXIT
FEAT="$T/docs/agora/feat"; mkdir -p "$FEAT"
PROJ="$T/docs/agora/agora.project.json"
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }
task()    { printf '%s' "$1" > "$FEAT/agora.json"; }
project() { printf '%s' "$1" > "$PROJ"; }
# jget <python-expr on d> [extra resolve-config args...]
jget() { local e="$1"; shift; "$RC" --feature-dir "$FEAT" "$@" 2>/dev/null | python3 -c "import json,sys;d=json.load(sys.stdin);print($e)"; }
src()  { local k="$1"; shift; "$RC" --feature-dir "$FEAT" --explain "$@" 2>/dev/null | awk -v k="$k" '/^-{5,} /{t=1;next} t && $1==k {print $NF}'; }

# --- SDD feature: no prd keys leak in ---
task '{"feature":"feat","suite":"sdd","stage":"design"}'
[ "$(jget '"commit_mode" in d')" = "False" ] && ok "an sdd feature does not get commit_mode" || fail "commit_mode leaked into an sdd feature"
[ "$(jget '"jira" in d')" = "False" ] && ok "an sdd feature does not get jira" || fail "jira leaked into an sdd feature"

# --- prd feature: prd defaults present ---
task '{"feature":"feat","suite":"prd","stage":"refine","commit_mode":"","jira":{},"confluence":{},"stages":{},"feature_branch":""}'
[ "$(jget 'd["commit_mode"]')" = "auto" ] && ok "prd feature gets the built-in commit_mode" || fail "commit_mode default missing"
[ "$(src commit_mode)" = "default" ] && ok "commit_mode source is default" || fail "commit_mode source wrong: $(src commit_mode)"
[ "$(jget 'd["jira"]')" = "{}" ] && ok "empty jira {} inherits (unset)" || fail "jira default wrong: $(jget 'd["jira"]')"

# --- dict merge: project_key from project, epic_key from task ---
project '{"jira":{"project_key":"PROJ","cloud_id":"abc"},"confluence":{"space_key":"ENG","parent_page_id":"123"},"commit_mode":"ask"}'
task '{"feature":"feat","suite":"prd","stage":"refine","jira":{"epic_key":"PROJ-120"},"confluence":{}}'
[ "$(jget 'd["jira"]["project_key"]+"/"+d["jira"]["epic_key"]+"/"+d["jira"]["cloud_id"]')" = "PROJ/PROJ-120/abc" ] \
  && ok "jira merges per sub-key (project_key+cloud_id from project, epic_key from task)" || fail "jira merge wrong: $(jget 'd["jira"]')"
[ "$(src jira)" = "merged" ] && ok "a merged dict reports source 'merged'" || fail "jira source wrong: $(src jira)"
[ "$(jget 'd["confluence"]["space_key"]')" = "ENG" ] && ok "empty task confluence {} inherits the project dict" || fail "confluence inherit wrong"
[ "$(src confluence)" = "project" ] && ok "confluence source is project" || fail "confluence source: $(src confluence)"
[ "$(jget 'd["commit_mode"]')" = "ask" ] && ok "project commit_mode overrides the default" || fail "commit_mode project override wrong"
task '{"feature":"feat","suite":"prd","stage":"refine","jira":{"project_key":"NEW"}}'
[ "$(jget 'd["jira"]["project_key"]')" = "NEW" ] && ok "task sub-key wins over project sub-key" || fail "task sub-key did not win"

# --- stages: per-stage overrides ---
project '{"agent_c_cmd":"claude-sonnet","stages":{"edd":{"agent_c_cmd":"claude-opus"},"implement":{"agent_b_cmd":"claude-sonnet"}}}'
task '{"feature":"feat","suite":"prd","stage":"edd","stages":{"implement":{"agent_b_cmd":"codex"}}}'
[ "$(jget 'd["agent_c_cmd"]' --stage edd)" = "claude-opus" ] && ok "--stage edd applies the project stage override for C" || fail "stage edd override missing"
[ "$(src agent_c_cmd --stage edd)" = "project:stages.edd" ] && ok "stage override names its source" || fail "stage source wrong: $(src agent_c_cmd --stage edd)"
[ "$(jget 'd["agent_c_cmd"]' --stage refine)" = "claude-sonnet" ] && ok "a stage without an override keeps the flat value" || fail "refine got a wrong C"
[ "$(jget 'd["agent_c_cmd"]')" = "claude-sonnet" ] && ok "without --stage no override is applied" || fail "override applied without --stage"
[ "$(jget 'd["agent_b_cmd"]' --stage implement)" = "codex" ] && ok "task stage override beats project stage override" || fail "task stage override lost"
[ "$(src agent_b_cmd --stage implement)" = "task:stages.implement" ] && ok "task stage source named" || fail "task stage source: $(src agent_b_cmd --stage implement)"

# --- validation ---
rm -f "$PROJ"
task '{"feature":"feat","suite":"prd","stage":"edd","commit_mode":"sometimes"}'
"$RC" --feature-dir "$FEAT" --validate >/dev/null 2>&1; got=$?
[ $got -eq 4 ] && ok "--validate rejects an unknown commit_mode (exit 4)" || fail "bad commit_mode exit $got"
task '{"feature":"feat","suite":"prd","stage":"edd","stages":{"edd":{"agent_a_cmd":"codex"}}}'
"$RC" --feature-dir "$FEAT" --validate >/dev/null 2>&1; got=$?
[ $got -eq 0 ] && ok "a non-Claude A override for another stage does not fail the flat validation" || fail "flat validation failed on a stage-only override (exit $got)"
"$RC" --feature-dir "$FEAT" --validate --stage edd 2>"$T/err" >/dev/null; got=$?
[ $got -eq 4 ] && grep -q 'stages.edd' "$T/err" && ok "--stage edd --validate rejects a non-Claude A override and names it" || fail "stage A override not rejected (exit $got): $(cat "$T/err")"
task '{"feature":"feat","suite":"prd","stage":"edd","stages":{"edd":{"project_dir":"/x"}}}'
"$RC" --feature-dir "$FEAT" --stage edd 2>"$T/err" >/dev/null
grep -q 'not overridable per stage' "$T/err" && ok "a non-overridable key in stages is warned about" || fail "no warning for stages.edd.project_dir"

# --- --dispatch: how each role runs (native Claude subagent vs run-model.sh CLI) ---
rm -f "$PROJ"
task '{"feature":"feat","suite":"prd","stage":"edd","agent_a_cmd":"claude-opus-write","agent_b_cmd":"codex","agent_c_cmd":"claude-sonnet"}'
[ "$(jget 'd["dispatch"]["a"]' --dispatch)" = "native:opus" ] && ok "claude-opus-write dispatches as a native opus subagent" || fail "dispatch a: $(jget 'd.get("dispatch")' --dispatch)"
[ "$(jget 'd["dispatch"]["b"]' --dispatch)" = "cli" ] && ok "codex dispatches through run-model.sh (cli)" || fail "dispatch b wrong"
[ "$(jget 'd["dispatch"]["c"]' --dispatch)" = "native:sonnet" ] && ok "claude-sonnet dispatches as a native sonnet subagent" || fail "dispatch c wrong"
task '{"feature":"feat","suite":"prd","stage":"edd","agent_a_cmd":"claude","agent_b_cmd":"claude-personal-opus","agent_c_cmd":"claude-work-sonnet"}'
[ "$(jget 'd["dispatch"]["a"]' --dispatch)" = "native:inherit" ] && ok "plain claude inherits the session model" || fail "dispatch claude wrong"
[ "$(jget 'd["dispatch"]["b"]' --dispatch)" = "cli" ] && ok "another account (claude-personal-*) must use the CLI" || fail "claude-personal not cli"
[ "$(jget 'd["dispatch"]["c"]' --dispatch)" = "cli" ] && ok "an explicit profile (claude-work-*) must use the CLI" || fail "claude-work not cli"
[ "$(jget '"dispatch" in d')" = "False" ] && ok "no dispatch block without --dispatch" || fail "dispatch leaked"

# --- existing behaviour unchanged ---
bash "$HERE/test-resolve-config.sh" >/dev/null 2>&1 && ok "existing resolve-config test still passes" || fail "existing resolve-config test broke"

exit $rc
