#!/usr/bin/env bash
#
# Guard: every stage SKILL states the subagent-dispatch architecture consistently.
#
# History: the loop diagrams kept superseded "inline (orchestrator) author" text long after the
# architecture moved to lean-orchestrator + dispatched subagents. An executing agent follows the
# LOOP, not the Roles prose, so that stale text licensed the orchestrator to author inline —
# putting full drafts/reviews in its context and skipping the clean+verify pass. Twice now, stale
# text in these files has driven a wrong decision at runtime; this test makes it fail loudly.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
rc=0
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }

# verify-fix is deliberately NOT in this list: it is an interactive adjudication stage whose
# conversation must be in-session (workers cannot ask the user), so the standard lean-orchestrator
# checks do not apply. Its own guards live in test-prompt-contract.sh.
STAGES="requirements tech-design implement verify sdd-requirements sdd-design sdd-tasks sdd-implement sdd-verify
        prd-refine prd-stories prd-edd prd-plan prd-implement prd-verify"

for s in $STAGES; do
  f="$ROOT/skills/$s/SKILL.md"
  [ -s "$f" ] || { fail "missing skills/$s/SKILL.md"; continue; }
  n=0

  # 1. No superseded inline-author language anywhere in the skill.
  if grep -nE 'inline \(orchestrator\)|inline if( non-write)? `?claude|authors? inline|implements? inline' "$f" >/dev/null; then
    fail "$s: superseded inline-author language is back — the orchestrator must DISPATCH, never author/implement itself"
    grep -nE 'inline \(orchestrator\)|inline if( non-write)? `?claude|authors? inline|implements? inline' "$f" | sed 's/^/        /'
    n=1
  fi

  # 2. The Roles section must actually say the orchestrator dispatches subagents.
  grep -qE 'dispatch(es)? (native )?Claude subagents?' "$f" \
    || { fail "$s: Roles does not state that the orchestrator dispatches Claude subagents"; n=1; }

  # 3. The orchestrator-stays-lean invariant must be stated (paths + summaries, not full content).
  grep -qE 'paths \*\*?\+ ?summaries|paths \+ summaries' "$f" \
    || { fail "$s: missing the 'holds paths + summaries, not full drafts/reviews' invariant"; n=1; }

  # 4. The degraded fallback must be documented — and marked as NOT equivalent.
  if grep -q 'If subagent dispatch is unavailable' "$f"; then
    grep -qE 'NOT an equivalent' "$f" \
      || { fail "$s: fallback section must be marked 'NOT an equivalent'"; n=1; }
    grep -qE 'clean \+ verify the raw output itself' "$f" \
      || { fail "$s: fallback must require the orchestrator to do clean+verify itself"; n=1; }
    grep -qE 'occupy orchestrator context' "$f" \
      || { fail "$s: fallback must warn about orchestrator context cost"; n=1; }
    # Invoking the skill IS the consent to dispatch. An earlier wording told the agent to surface the
    # conflict and ask, which made every single run open with a permission question.
    grep -qE 'Do not ask the user to re-authorise dispatch' "$f" \
      || { fail "$s: fallback must state that invocation is consent (else it prompts every run)"; n=1; }
  else
    fail "$s: no 'If subagent dispatch is unavailable' fallback section"; n=1
  fi

  [ "$n" -eq 0 ] && ok "$s: dispatch architecture stated consistently (+ bounded fallback)"
done

exit $rc
