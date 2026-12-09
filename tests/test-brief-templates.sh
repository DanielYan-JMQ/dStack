#!/usr/bin/env bash
#
# Guard: subagent briefs are templates with named slots, not freehand prose.
# PROJ-57 traced three injected errors to freehand orchestrator briefs, including a P1 that
# recurred purely because a standing requirement was carried in one brief and dropped from
# the next. A slot can be empty ("none"), but it cannot be silently absent.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
rc=0
fail() { echo "  FAIL: $*"; rc=1; }
ok()   { echo "  ok: $*"; }

req() { # req <file> <token> <label>
  grep -qF "$2" "$ROOT/$1" || { fail "$1: missing $3 ('$2')"; rc=1; }
}

for s in implement sdd-implement; do
  f="skills/$s/SKILL.md"
  req "$f" '### Implementer brief template' 'implementer brief template'
  for slot in '{PLAN_OR_TASK_PATH}' '{REPO_WORKING_SET}' '{PRIOR_REVIEW_PATH}' \
              '{RATIFIED_AND_DEVIATIONS}' '{STANDING_REQUIREMENTS}' '{VERIFY_COMMANDS}'; do
    req "$f" "$slot" "brief slot"
  done
  req "$f" 'standing_requirements.md' 'standing requirements file convention'
  req "$f" 'write `none`' 'explicit-none slot rule'
done

for s in verify-fix sdd-verify-fix prd-verify-fix; do
  f="skills/$s/SKILL.md"
  req "$f" '### Analyst brief template' 'analyst brief template'
  for slot in '{FINDINGS_DOC_PATH}' '{FEATURE_DIR}' '{SCOPE_NOTE}' '{KNOWN_STATE_PATHS}'; do
    req "$f" "$slot" "analyst brief slot"
  done
  req "$f" '### Micro-fix brief template' 'micro-fix brief template'
  for slot in '{ACCEPTED_FINDINGS_VERBATIM}' '{STANDING_REQUIREMENTS}' '{VERIFY_COMMANDS}'; do
    req "$f" "$slot" "micro-fix brief slot"
  done
  req "$f" 'standing_requirements.md' 'standing requirements file convention'
  req "$f" '`none` is explicit, never silent' 'explicit-none slot rule'
done

[ $rc -eq 0 ] && ok "all four SKILLs carry slot-templated briefs"
exit $rc
