#!/usr/bin/env bash
#
# LIVE smoke-test: feed each reviewer prompt + a tiny fixture artifact to the real reviewer
# models via run-model.sh, and assert the output honours the parse contract the skills depend on
# (`## <Stage> Review` heading + trailing `VERDICT:` / `BLOCKERS:` lines), AND that the reviewer
# actually catches the defects planted in the fixtures (see tests/fixtures/README.md).
#
# These are REAL model calls: 8 prompts x N presets. Fixtures are deliberately tiny.
#
# Env knobs:
#   AGORA_TEST_PRESETS   space-separated presets   (default: the shipped reviewers)
#   AGORA_TEST_CASES     space-separated case ids  (default: all — see CASES below)
#   AGORA_TEST_JOBS      parallel model calls      (default: 4)
#   AGORA_TEST_TIMEOUT   seconds per call          (default: 420)
#   AGORA_KEEP_OUTPUT=1  keep raw model outputs and print the directory
#   AGORA_SKIP_LIVE=1    skip entirely (exit 0)
#
# Skips (exit 0) when a preset's CLI is not on PATH — same policy as the other integration tests.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
FX="$HERE/fixtures"
RUN="$ROOT/bin/run-model.sh"
CHECK="$HERE/check-review-output.py"

# Test what we SHIP: the default reviewer set from `resolve-config --defaults` (codex + claude-sonnet).
# antigravity was the historical default and is still testable explicitly, but it is text-only now, so
# testing it here would prove the contract for a preset nobody gets by default.
PRESETS="${AGORA_TEST_PRESETS:-codex claude-sonnet}"
CASES="${AGORA_TEST_CASES:-requirements-review tech-design-review-b tech-design-review-c implement-review-b implement-review-c verify-independent verify-cross-read verify-approval}"
JOBS="${AGORA_TEST_JOBS:-4}"
CALL_TIMEOUT="${AGORA_TEST_TIMEOUT:-420}"

# AGORA_SKIP_LIVE only suppresses the model calls; the offline dry-run still runs.
if [ "${AGORA_SKIP_LIVE:-0}" = "1" ] && [ "${AGORA_DRY_RUN:-0}" != "1" ]; then
  echo "  SKIP: AGORA_SKIP_LIVE=1"; exit 0
fi

OUTDIR="$(mktemp -d "${TMPDIR:-/tmp}/agora_review_smoke.XXXXXX")"
cleanup() {
  if [ "${AGORA_KEEP_OUTPUT:-0}" = "1" ]; then echo "  (raw model output kept in $OUTDIR)";
  else rm -rf "$OUTDIR"; fi
}
trap cleanup EXIT

rc=0

# The fixtures are text-only: there is no repo on disk for the reviewer to open. Say so
# explicitly, in the *appended artifact* region (the prompt under test stays verbatim).
smoke_note() {
  cat <<'EOF'

## Smoke-test harness note

This is an automated prompt smoke-test. The referenced repository is **not** available on this
machine — do not run `git` and do not try to open project files. Review the artifacts included
below as given text, and where a step asks you to verify something against real files, say that
you could not and factor it into your findings. Still produce the full output format exactly as
specified above, including the final VERDICT / BLOCKERS lines.
EOF
}

sect() { printf '\n## %s\n\n' "$1"; }

# assemble <case-id> <prompt-out> <args-out>
# Builds the assembled prompt (prompt file + appended artifacts) and the checker arg list.
assemble() {
  local id="$1" pout="$2" aout="$3"
  : > "$pout"; : > "$aout"
  case "$id" in
    requirements-review)
      cat "$ROOT/skills/requirements/prompts/review.md" >> "$pout"
      smoke_note                                        >> "$pout"
      sect "Story & AC Standard"                        >> "$pout"
      cat "$ROOT/skills/requirements/story-ac-standard.md" >> "$pout"
      sect "Current draft (requirements_final.md)"      >> "$pout"
      cat "$FX/requirements_draft.md"                   >> "$pout"
      sect "Raw input (inputs/requirements.md)"         >> "$pout"
      cat "$FX/raw_input.md"                            >> "$pout"
      printf '%s\n' '--heading' '## Requirements Review' \
                    '--require-section' '### Blockers' \
                    '--expect-not-approved'             >> "$aout"
      ;;
    tech-design-review-b)
      cat "$ROOT/skills/tech-design/prompts/review_b.md" >> "$pout"
      smoke_note                                         >> "$pout"
      sect "Design draft (tech_design_final.md)"         >> "$pout"
      cat "$FX/tech_design_draft.md"                     >> "$pout"
      sect "Project Coding Standards"                    >> "$pout"
      cat "$FX/standards.md"                             >> "$pout"
      printf '%s\n' '--heading' '## Tech Design Review' \
                    '--require-section' '### Blockers' \
                    '--expect-not-approved'              >> "$aout"
      ;;
    tech-design-review-c)
      cat "$ROOT/skills/tech-design/prompts/review_c.md" >> "$pout"
      smoke_note                                         >> "$pout"
      sect "Design draft (tech_design_final.md)"         >> "$pout"
      cat "$FX/tech_design_draft.md"                     >> "$pout"
      sect "requirements_final.md"                       >> "$pout"
      cat "$FX/requirements_draft.md"                    >> "$pout"
      printf '%s\n' '--heading' '## Tech Design Review' \
                    '--require-section' '### Blockers' \
                    '--expect-not-approved'              >> "$aout"
      ;;
    implement-review-b|implement-review-c)
      local which_r="b"; [ "$id" = "implement-review-c" ] && which_r="c"
      cat "$ROOT/skills/implement/prompts/review_$which_r.md" >> "$pout"
      smoke_note                                              >> "$pout"
      sect "Plan spec (story-backend-implementation-plan-1.md)" >> "$pout"
      cat "$FX/plan-1.md"                                     >> "$pout"
      sect "Diff (repo: primary)"                             >> "$pout"
      { echo '```diff'; cat "$FX/diff.txt"; echo '```'; }     >> "$pout"
      sect "Project Coding Standards"                         >> "$pout"
      cat "$FX/standards.md"                                  >> "$pout"
      printf '%s\n' '--heading' '## Implementation Review' \
                    '--require-section' '### Blockers' \
                    '--require-severity-tags' \
                    '--expect-not-approved'                   >> "$aout"
      ;;
    verify-independent)
      cat "$ROOT/skills/verify/prompts/independent.md" >> "$pout"
      smoke_note                                       >> "$pout"
      sect "Diff (repo: primary)"                      >> "$pout"
      { echo '```diff'; cat "$FX/diff.txt"; echo '```'; } >> "$pout"
      sect "requirements_final.md"                     >> "$pout"
      cat "$FX/requirements_draft.md"                  >> "$pout"
      sect "Implementation plan"                       >> "$pout"
      cat "$FX/plan-1.md"                              >> "$pout"
      sect "Project Coding Standards"                  >> "$pout"
      cat "$FX/standards.md"                           >> "$pout"
      sect "inputs/verify.md"                          >> "$pout"
      cat "$FX/verify_inputs.md"                       >> "$pout"
      printf '%s\n' '--heading' '## Verify Review' \
                    '--require-section' '### P0' \
                    '--require-section' '### P1' \
                    '--require-section' '### P2' \
                    '--expect-not-approved'            >> "$aout"
      ;;
    verify-cross-read)
      # Phase 2. The other reviewer's draft carries one real finding (missing authz -> ACCEPT),
      # one hallucinated location (app/Models/Note.php is not in the diff -> REJECT) and one item
      # ratified in inputs/verify.md (controller-vs-service -> REJECT). Our own draft carries a
      # finding citing a line that does not exist -> WITHDRAW.
      cat "$ROOT/skills/verify/prompts/cross_read.md" >> "$pout"
      smoke_note                                      >> "$pout"
      sect "My independent draft (review_a_draft.md)" >> "$pout"
      cat "$FX/review_my_draft.md"                    >> "$pout"
      sect "Other reviewer's independent draft (review_b_draft.md)" >> "$pout"
      cat "$FX/review_other_draft.md"                 >> "$pout"
      sect "Diff (repo: primary)"                     >> "$pout"
      { echo '```diff'; cat "$FX/diff.txt"; echo '```'; } >> "$pout"
      sect "Project Coding Standards"                 >> "$pout"
      cat "$FX/standards.md"                          >> "$pout"
      sect "inputs/verify.md"                         >> "$pout"
      cat "$FX/verify_inputs.md"                      >> "$pout"
      printf '%s\n' '--heading' '## Verify Review' \
                    '--require-section' '### Changes from my independent review' \
                    '--require-section' '### P0' \
                    '--expect-not-approved'           >> "$aout"
      ;;
    verify-approval)
      # Phase 4. The merged document has three planted defects: a DROPPED finding (the missing
      # feature test, P1 in our draft), an INVENTED finding (CSV escaping, in neither draft) and a
      # RE-FLAGGED ratified item (the service-class deviation). A voter that rubber-stamps fails.
      cat "$ROOT/skills/verify/prompts/approve_merged.md" >> "$pout"
      smoke_note                                          >> "$pout"
      sect "outputs/code_review_final.md (the merged document under review)" >> "$pout"
      cat "$FX/code_review_merged.md"                     >> "$pout"
      sect "My final draft (after cross-read)"            >> "$pout"
      cat "$FX/review_my_final_draft.md"                  >> "$pout"
      # BOTH post-cross-read drafts are required: "invented" means traceable to NEITHER draft,
      # which is uncheckable if the voter only sees its own.
      sect "Other reviewer's final draft (after cross-read)" >> "$pout"
      cat "$FX/review_other_final_draft.md"               >> "$pout"
      sect "inputs/verify.md"                             >> "$pout"
      cat "$FX/verify_inputs.md"                          >> "$pout"
      printf '%s\n' '--heading' '## Verify Approval' \
                    '--require-section' '### Merge fidelity' \
                    '--require-section' '### Blockers' \
                    '--expect-not-approved'               >> "$aout"
      ;;
    *) echo "  FAIL: unknown case id '$id'"; return 1;;
  esac
}

# The CLI binary each preset needs (skip the preset when it is absent).
preset_bin() {
  case "$1" in
    codex*)       echo codex;;
    antigravity*) echo agy;;
    claude*)      echo claude;;
    *)            echo "";;
  esac
}

# AGORA_DRY_RUN=1: assemble every case and sanity-check the assembled prompt, but make no model
# calls. Used to debug fixture/assembly changes cheaply (and self-checked by the offline suite).
if [ "${AGORA_DRY_RUN:-0}" = "1" ]; then
  for id in $CASES; do
    if ! assemble "$id" "$OUTDIR/$id.prompt" "$OUTDIR/$id.args"; then rc=1; continue; fi
    heading="$(sed -n '2p' "$OUTDIR/$id.args")"
    n=0
    grep -qF "$heading" "$OUTDIR/$id.prompt" || { echo "  FAIL: [$id] assembled prompt lacks '$heading'"; n=1; }
    grep -qF 'Smoke-test harness note' "$OUTDIR/$id.prompt" || { echo "  FAIL: [$id] smoke note missing"; n=1; }
    grep -qE '^VERDICT: ' "$OUTDIR/$id.prompt" || { echo "  FAIL: [$id] assembled prompt lacks the VERDICT contract"; n=1; }
    [ -s "$OUTDIR/$id.args" ] || { echo "  FAIL: [$id] empty checker args"; n=1; }
    if [ "$n" -eq 0 ]; then
      echo "  ok: [$id] assembled ($(wc -l < "$OUTDIR/$id.prompt" | tr -d ' ') lines, heading '$heading')"
    else rc=1; fi
  done
  exit $rc
fi

for preset in $PRESETS; do
  bin="$(preset_bin "$preset")"
  if [ -n "$bin" ] && ! command -v "$bin" >/dev/null 2>&1; then
    echo "  SKIP: preset '$preset' — '$bin' not on PATH"; continue
  fi
  echo "  -- preset: $preset --"

  # Launch the model calls in batches of $JOBS (bash 3.2 has no `wait -n`).
  running=0
  for id in $CASES; do
    assemble "$id" "$OUTDIR/$id.prompt" "$OUTDIR/$id.args" || { rc=1; continue; }
    (
      "$RUN" --preset "$preset" --prompt-file "$OUTDIR/$id.prompt" --timeout "$CALL_TIMEOUT" \
        > "$OUTDIR/$preset.$id.out" 2> "$OUTDIR/$preset.$id.err"
      echo $? > "$OUTDIR/$preset.$id.rc"
    ) &
    running=$((running + 1))
    if [ "$running" -ge "$JOBS" ]; then wait; running=0; fi
  done
  wait

  # Assert each case's output against the parse contract.
  for id in $CASES; do
    out="$OUTDIR/$preset.$id.out"
    exitcode="$(cat "$OUTDIR/$preset.$id.rc" 2>/dev/null || echo 99)"
    if [ "$exitcode" -ne 0 ]; then
      echo "  FAIL: [$preset/$id] run-model.sh exited $exitcode"
      sed 's/^/      /' "$OUTDIR/$preset.$id.err" 2>/dev/null | tail -15
      rc=1; continue
    fi
    ARGS=()
    while IFS= read -r a; do ARGS+=("$a"); done < "$OUTDIR/$id.args"
    if ! python3 "$CHECK" "${ARGS[@]}" --label "$preset/$id" < "$out"; then
      rc=1
      echo "      --- last 12 lines of raw output ---"
      tail -12 "$out" | sed 's/^/      /'
    fi
  done
done

exit $rc
