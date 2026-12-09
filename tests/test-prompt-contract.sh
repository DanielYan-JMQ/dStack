#!/usr/bin/env bash
#
# Offline structural test: every stage prompt exists and declares the parse contract the
# skills rely on. No model calls — this runs everywhere, always, and catches the regression
# where someone edits a prompt and drops the VERDICT/BLOCKERS tail or the stage heading.
#
# Checks, per reviewer prompt:
#   • the `## <Stage> Review` heading the SKILL slices from
#   • a `VERDICT:` line listing the allowed verdicts, immediately followed by `BLOCKERS:`
#   • the "keep the final ... lines exactly as shown" instruction (the tail is load-bearing)
#   • a read-only / no-file-writes instruction
#   • the SAME stage heading appears in the owning SKILL.md hygiene section (cross-reference)
# Plus anchor checks for the composer prompts (author / implementer / merge).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
rc=0

fail() { echo "  FAIL: $*"; rc=1; }
ok()   { echo "  ok: $*"; }

# --- reviewer prompts: prompt-path | stage heading | owning SKILL.md ---
while IFS='|' read -r rel heading skill; do
  [ -n "$rel" ] || continue
  f="$ROOT/$rel"
  if [ ! -s "$f" ]; then fail "missing or empty prompt: $rel"; continue; fi

  n=0
  grep -qF "$heading" "$f"                       || { fail "$rel: no '$heading' heading";                       n=1; }
  grep -qE '^VERDICT: .*APPROVED' "$f"           || { fail "$rel: no 'VERDICT:' contract line";                 n=1; }
  grep -qE '^BLOCKERS: ' "$f"                    || { fail "$rel: no 'BLOCKERS:' contract line";                n=1; }
  grep -qE 'exactly as shown' "$f"               || { fail "$rel: missing the 'exactly as shown' instruction";  n=1; }
  grep -qiE 'read-only|no file writes' "$f"      || { fail "$rel: missing a read-only instruction";             n=1; }
  # The VERDICT/BLOCKERS pair must be adjacent and in order inside the output template.
  grep -A1 -E '^VERDICT: ' "$f" | grep -qE '^BLOCKERS: ' \
                                                 || { fail "$rel: 'BLOCKERS:' must immediately follow 'VERDICT:'"; n=1; }
  # Cross-reference: the owning SKILL.md must slice from the same heading.
  grep -qF "$heading" "$ROOT/$skill"             || { fail "$rel: heading '$heading' not referenced in $skill"; n=1; }

  [ "$n" -eq 0 ] && ok "$rel: contract intact ('$heading' + VERDICT/BLOCKERS tail)"
done <<'EOF'
skills/requirements/prompts/review.md|## Requirements Review|skills/requirements/SKILL.md
skills/tech-design/prompts/review_b.md|## Tech Design Review|skills/tech-design/SKILL.md
skills/tech-design/prompts/review_c.md|## Tech Design Review|skills/tech-design/SKILL.md
skills/implement/prompts/review_b.md|## Implementation Review|skills/implement/SKILL.md
skills/implement/prompts/review_c.md|## Implementation Review|skills/implement/SKILL.md
skills/verify/prompts/independent.md|## Verify Review|skills/verify/SKILL.md
skills/verify/prompts/cross_read.md|## Verify Review|skills/verify/SKILL.md
skills/verify/prompts/approve_merged.md|## Verify Approval|skills/verify/SKILL.md
skills/sdd-requirements/prompts/review.md|## Requirements Review|skills/sdd-requirements/SKILL.md
skills/sdd-design/prompts/review_b.md|## Design Review|skills/sdd-design/SKILL.md
skills/sdd-design/prompts/review_c.md|## Design Review|skills/sdd-design/SKILL.md
skills/sdd-tasks/prompts/review.md|## Tasks Review|skills/sdd-tasks/SKILL.md
skills/sdd-implement/prompts/review_b.md|## Implementation Review|skills/sdd-implement/SKILL.md
skills/sdd-implement/prompts/review_c.md|## Implementation Review|skills/sdd-implement/SKILL.md
skills/sdd-verify/prompts/independent.md|## Verify Review|skills/sdd-verify/SKILL.md
skills/sdd-verify/prompts/cross_read.md|## Verify Review|skills/sdd-verify/SKILL.md
skills/sdd-verify/prompts/reverify.md|## Verify Review|skills/sdd-verify/SKILL.md
skills/sdd-verify/prompts/approve_merged.md|## Verify Approval|skills/sdd-verify/SKILL.md
skills/prd-refine/prompts/review_b.md|## PRD Review|skills/prd-refine/SKILL.md
skills/prd-refine/prompts/review_c.md|## PRD Review|skills/prd-refine/SKILL.md
skills/prd-stories/prompts/review.md|## Stories Review|skills/prd-stories/SKILL.md
skills/prd-edd/prompts/review_b.md|## EDD Review|skills/prd-edd/SKILL.md
skills/prd-edd/prompts/review_c.md|## EDD Review|skills/prd-edd/SKILL.md
skills/prd-plan/prompts/review.md|## Plan Review|skills/prd-plan/SKILL.md
skills/prd-implement/prompts/review_b.md|## Implementation Review|skills/prd-implement/SKILL.md
skills/prd-implement/prompts/review_c.md|## Implementation Review|skills/prd-implement/SKILL.md
skills/prd-verify/prompts/independent.md|## Verify Review|skills/prd-verify/SKILL.md
skills/prd-verify/prompts/cross_read.md|## Verify Review|skills/prd-verify/SKILL.md
skills/prd-verify/prompts/reverify.md|## Verify Review|skills/prd-verify/SKILL.md
skills/prd-verify/prompts/approve_merged.md|## Verify Approval|skills/prd-verify/SKILL.md
EOF

# --- composer prompts: anchors the skills depend on ---
A="$ROOT/skills/tech-design/prompts/author.md"
if [ -s "$A" ]; then
  n=0
  grep -qF '## Codebase Findings'    "$A" || { fail "tech-design/author.md: no '## Codebase Findings' requirement"; n=1; }
  grep -qF '## Implementation Plans' "$A" || { fail "tech-design/author.md: no '## Implementation Plans' spec";     n=1; }
  grep -qF '### Plan N'              "$A" || { fail "tech-design/author.md: no '### Plan N' format spec";           n=1; }
  grep -qF '#### Distilled Context'  "$A" || { fail "tech-design/author.md: no '#### Distilled Context' spec";      n=1; }
  [ "$n" -eq 0 ] && ok "tech-design/author.md: plan-format anchors present"
else fail "missing skills/tech-design/prompts/author.md"; fi

AD="$ROOT/skills/sdd-design/prompts/author.md"
if [ -s "$AD" ]; then
  n=0
  grep -qF '## Codebase Findings'          "$AD" || { fail "sdd-design/author.md: no '## Codebase Findings' requirement"; n=1; }
  grep -qF 'Blast Radius'                  "$AD" || { fail "sdd-design/author.md: no 'Blast Radius' spec";               n=1; }
  grep -qF 'Failure Modes & Edge Cases'    "$AD" || { fail "sdd-design/author.md: no 'Failure Modes & Edge Cases' spec"; n=1; }
  [ "$n" -eq 0 ] && ok "sdd-design/author.md: design-format anchors present"
else fail "missing skills/sdd-design/prompts/author.md"; fi

AT="$ROOT/skills/sdd-tasks/prompts/author.md"
if [ -s "$AT" ]; then
  n=0
  grep -qF '### Task N'                       "$AT" || { fail "sdd-tasks/author.md: no '### Task N' format spec";              n=1; }
  grep -qF '#### Distilled Context'           "$AT" || { fail "sdd-tasks/author.md: no '#### Distilled Context' spec";         n=1; }
  grep -qF '#### Files to Create / Modify'    "$AT" || { fail "sdd-tasks/author.md: no '#### Files to Create / Modify' spec"; n=1; }
  [ "$n" -eq 0 ] && ok "sdd-tasks/author.md: task-format anchors present"
else fail "missing skills/sdd-tasks/prompts/author.md"; fi

for su in implement sdd-implement prd-implement; do
  I="$ROOT/skills/$su/prompts/implementer.md"
  if [ -s "$I" ]; then
    n=0
    grep -qiE 'never commit|never run .git commit' "$I" || { fail "$su/implementer.md: no 'never commit' rule"; n=1; }
    grep -qF 'working_notes.md'                    "$I" || { fail "$su/implementer.md: no working_notes.md rule"; n=1; }
    grep -qE 'P0 .* P1 .* P2'                      "$I" || { fail "$su/implementer.md: no P0→P1→P2 resolution order"; n=1; }
    grep -qiE 'mutate the guard'                   "$I" || { fail "$su/implementer.md: no mutation-proof requirement"; n=1; }
    grep -qiE 'revert the mutation'                "$I" || { fail "$su/implementer.md: mutation-proof must include the revert step"; n=1; }
    [ "$n" -eq 0 ] && ok "$su/implementer.md: implementer anchors present (incl. mutation-proof)"
  else fail "missing skills/$su/prompts/implementer.md"; fi
done

for su in verify-fix sdd-verify-fix prd-verify-fix; do
  RP="$ROOT/skills/$su/prompts/remediation_plan.md"
  if [ -s "$RP" ]; then
    n=0
    case "$su" in
      verify-fix)     grep -qF 'story-backend-implementation-plan-fix' "$RP" \
                         || { fail "$su/remediation_plan.md: no story-backend-implementation-plan-fix filename"; n=1; } ;;
      sdd-verify-fix) grep -qF 'task-fix' "$RP" \
                         || { fail "$su/remediation_plan.md: no task-fix filename"; n=1; } ;;
      prd-verify-fix) grep -qF 'step-fix' "$RP" \
                         || { fail "$su/remediation_plan.md: no step-fix filename"; n=1; } ;;
    esac
    grep -qF '#### Distilled Context' "$RP" || { fail "$su/remediation_plan.md: must reuse the implement format"; n=1; }
    grep -qF '#### Tasks'             "$RP" || { fail "$su/remediation_plan.md: no Tasks section"; n=1; }
    grep -qiE 'closes:'               "$RP" || { fail "$su/remediation_plan.md: tasks must name the finding they close"; n=1; }
    grep -qiE 'disputed'              "$RP" || { fail "$su/remediation_plan.md: must exclude disputed findings"; n=1; }
    grep -qF '#### Rejected alternatives' "$RP" || { fail "$su/remediation_plan.md: no Rejected alternatives section"; n=1; }
    grep -qiE 'at least two' "$RP"    || { fail "$su/remediation_plan.md: rejected alternatives must require >=2 entries"; n=1; }
    [ "$n" -eq 0 ] && ok "$su/remediation_plan.md: remediation anchors present (incl. rejected alternatives)"
  else fail "missing skills/$su/prompts/remediation_plan.md"; fi
done

for su in verify-fix sdd-verify-fix prd-verify-fix; do
  AN="$ROOT/skills/$su/prompts/analyze.md"
  if [ -s "$AN" ]; then
    n=0
    grep -qF '## Verify-Fix Analysis' "$AN" || { fail "$su/analyze.md: no '## Verify-Fix Analysis' heading"; n=1; }
    for fld in 'Validity:' 'Recommendation:' 'Confidence:' 'Evidence:'; do
      grep -qF "$fld" "$AN" || { fail "$su/analyze.md: missing '$fld' field"; n=1; }
    done
    grep -qF 'FINDINGS:' "$AN"               || { fail "$su/analyze.md: no parseable FINDINGS tail"; n=1; }
    grep -qiE 'refut'    "$AN"               || { fail "$su/analyze.md: must be adversarial (attempt to refute)"; n=1; }
    grep -qiE 'REJECT.*[Rr]equires refuting evidence|Requires refuting evidence' "$AN" \
                                             || { fail "$su/analyze.md: REJECT must require refuting evidence"; n=1; }
    grep -qiE 'read-only' "$AN"              || { fail "$su/analyze.md: missing read-only instruction"; n=1; }
    # The harness blocks report-shaped file writes from subagents (hit twice in PROJ-57):
    # the analyst must RETURN the document; the orchestrator persists it.
    grep -qiE 'do not write any file' "$AN"  || { fail "$su/analyze.md: analyst must be told not to write files"; n=1; }
    grep -qiE 'final message' "$AN"          || { fail "$su/analyze.md: analyst must return the document as its final message"; n=1; }
    grep -qE 'write your analysis to' "$AN" && { fail "$su/analyze.md: still instructs the subagent to write analysis.md"; n=1; }
    grep -qiE 'orchestrator (writes|persists)' "$ROOT/skills/$su/SKILL.md" \
                                             || { fail "$su/SKILL.md: orchestrator must be named as the analysis.md writer"; n=1; }
    [ "$n" -eq 0 ] && ok "$su/analyze.md: adjudication anchors present (return-as-text)"
  else fail "missing skills/$su/prompts/analyze.md"; fi
done

# verify-fix must gate its dangerous paths: user-only records, evidence-gated P0/P1 rejection, cycle cap.
VF="$ROOT/skills/verify-fix/SKILL.md"; n=0
grep -qF 'Only user answers create records'      "$VF" || { fail "verify-fix/SKILL.md: missing user-only-records guard"; n=1; }
grep -qiE 'REJECT of a P0/P1 requires refuting evidence' "$VF" || { fail "verify-fix/SKILL.md: missing evidence gate on P0/P1 rejection"; n=1; }
grep -qF 'verify_cycles >= 2'                    "$VF" || { fail "verify-fix/SKILL.md: missing the remediation cycle cap"; n=1; }
grep -qF 'follow_ups.md'                         "$VF" || { fail "verify-fix/SKILL.md: no FU ledger"; n=1; }
grep -qiE 'batched \*\*by recommended disposition' "$VF" || { fail "verify-fix/SKILL.md: must batch by disposition, not severity"; n=1; }
[ "$n" -eq 0 ] && ok "verify-fix/SKILL.md: adjudication guards present"

# sdd-verify-fix must gate its dangerous paths too: user-only records, evidence-gated P0/P1 rejection, cycle cap.
VFS="$ROOT/skills/sdd-verify-fix/SKILL.md"; n=0
grep -qF 'Only user answers create records'      "$VFS" || { fail "sdd-verify-fix/SKILL.md: missing user-only-records guard"; n=1; }
grep -qiE 'REJECT of a P0/P1 requires refuting evidence' "$VFS" || { fail "sdd-verify-fix/SKILL.md: missing evidence gate on P0/P1 rejection"; n=1; }
grep -qF 'verify_cycles >= 2'                    "$VFS" || { fail "sdd-verify-fix/SKILL.md: missing the remediation cycle cap"; n=1; }
grep -qF 'follow_ups.md'                         "$VFS" || { fail "sdd-verify-fix/SKILL.md: no FU ledger"; n=1; }
grep -qiE 'batched \*\*by recommended disposition' "$VFS" || { fail "sdd-verify-fix/SKILL.md: must batch by disposition, not severity"; n=1; }
[ "$n" -eq 0 ] && ok "sdd-verify-fix/SKILL.md: adjudication guards present"

# prd-verify-fix must gate its dangerous paths too.
VFP="$ROOT/skills/prd-verify-fix/SKILL.md"; n=0
grep -qF 'Only user answers create records'      "$VFP" || { fail "prd-verify-fix/SKILL.md: missing user-only-records guard"; n=1; }
grep -qiE 'REJECT of a P0/P1 requires refuting evidence' "$VFP" || { fail "prd-verify-fix/SKILL.md: missing evidence gate on P0/P1 rejection"; n=1; }
grep -qF 'verify_cycles >= 2'                    "$VFP" || { fail "prd-verify-fix/SKILL.md: missing the remediation cycle cap"; n=1; }
grep -qF 'follow_ups.md'                         "$VFP" || { fail "prd-verify-fix/SKILL.md: no FU ledger"; n=1; }
grep -qiE 'batched \*\*by recommended disposition' "$VFP" || { fail "prd-verify-fix/SKILL.md: must batch by disposition, not severity"; n=1; }
[ "$n" -eq 0 ] && ok "prd-verify-fix/SKILL.md: adjudication guards present"

# prd-verify must define its exits too.
VSP="$ROOT/skills/prd-verify/SKILL.md"; n=0
grep -qF 'stage = done'        "$VSP" || { fail "prd-verify/SKILL.md: no clean exit (stage = done)"; n=1; }
grep -qF 'prd-verify-fix'      "$VSP" || { fail "prd-verify/SKILL.md: open findings must hand to prd-verify-fix"; n=1; }
grep -qF 'verify_cycles'       "$VSP" || { fail "prd-verify/SKILL.md: no remediation cycle counter"; n=1; }
grep -qiE 'cycle cap|verify_cycles >= 2' "$VSP" || { fail "prd-verify/SKILL.md: no cycle cap"; n=1; }
grep -qF 'contract-check'      "$VSP" || { fail "prd-verify/SKILL.md: no cross-repo contract check"; n=1; }
[ "$n" -eq 0 ] && ok "prd-verify/SKILL.md: exit paths + contract check defined"

# Verify must define where findings go, or the stage terminates holding P0s with no consumer.
VS="$ROOT/skills/verify/SKILL.md"; n=0
grep -qF 'stage = done'        "$VS" || { fail "verify/SKILL.md: no clean exit (stage = done)"; n=1; }
grep -qF 'verify-fix'          "$VS" || { fail "verify/SKILL.md: open findings must hand to verify-fix"; n=1; }
grep -qF 'remediation plan'    "$VS" || { fail "verify/SKILL.md: no remediation-path description"; n=1; }
grep -qF 'verify_cycles'       "$VS" || { fail "verify/SKILL.md: no remediation cycle counter"; n=1; }
grep -qiE 'cycle cap|verify_cycles >= 2' "$VS" || { fail "verify/SKILL.md: no cycle cap (fix loop could ping-pong)"; n=1; }
[ "$n" -eq 0 ] && ok "verify/SKILL.md: exit paths defined (clean / remediation / human)"

# sdd-verify must define where findings go too, or the stage terminates holding P0s with no consumer.
VSS="$ROOT/skills/sdd-verify/SKILL.md"; n=0
grep -qF 'stage = done'        "$VSS" || { fail "sdd-verify/SKILL.md: no clean exit (stage = done)"; n=1; }
grep -qF 'verify-fix'          "$VSS" || { fail "sdd-verify/SKILL.md: open findings must hand to verify-fix"; n=1; }
grep -qF 'remediation task'    "$VSS" || { fail "sdd-verify/SKILL.md: no remediation-path description"; n=1; }
grep -qF 'verify_cycles'       "$VSS" || { fail "sdd-verify/SKILL.md: no remediation cycle counter"; n=1; }
grep -qiE 'cycle cap|verify_cycles >= 2' "$VSS" || { fail "sdd-verify/SKILL.md: no cycle cap (fix loop could ping-pong)"; n=1; }
[ "$n" -eq 0 ] && ok "sdd-verify/SKILL.md: exit paths defined (clean / remediation / human)"

M="$ROOT/skills/verify/prompts/merge.md"
if [ -s "$M" ]; then
  n=0
  grep -qF '# Consolidated Code Review'   "$M" || { fail "verify/merge.md: no '# Consolidated Code Review' output spec"; n=1; }
  grep -qF 'outputs/code_review_final.md' "$M" || { fail "verify/merge.md: does not name the output file";               n=1; }
  grep -qF '## P0 — Critical'             "$M" || { fail "verify/merge.md: no severity section spec";                    n=1; }
  [ "$n" -eq 0 ] && ok "verify/merge.md: merge anchors present"
else fail "missing skills/verify/prompts/merge.md"; fi

MS="$ROOT/skills/sdd-verify/prompts/merge.md"
if [ -s "$MS" ]; then
  n=0
  grep -qF '# Consolidated Code Review'   "$MS" || { fail "sdd-verify/merge.md: no '# Consolidated Code Review' output spec"; n=1; }
  grep -qF 'outputs/code_review_final.md' "$MS" || { fail "sdd-verify/merge.md: does not name the output file";               n=1; }
  grep -qF '## P0 — Critical'             "$MS" || { fail "sdd-verify/merge.md: no severity section spec";                    n=1; }
  [ "$n" -eq 0 ] && ok "sdd-verify/merge.md: merge anchors present"
else fail "missing skills/sdd-verify/prompts/merge.md"; fi

# --- no prompt is still a placeholder ---
placeholders=0
for p in "$ROOT"/skills/*/prompts/*.md; do
  if grep -qiE 'TODO: (fill|write)|is a placeholder|^<!-- *SKELETON' "$p"; then
    fail "prompt still marked placeholder: ${p#$ROOT/}"; placeholders=1
  fi
done
[ "$placeholders" -eq 0 ] && ok "no prompt is a placeholder"

# --- fixtures the live smoke-test depends on ---
missing_fx=0
for fx in requirements_draft.md raw_input.md tech_design_draft.md plan-1.md diff.txt standards.md \
          verify_inputs.md review_my_draft.md review_other_draft.md code_review_merged.md \
          review_my_final_draft.md review_other_final_draft.md; do
  [ -s "$HERE/fixtures/$fx" ] || { fail "missing smoke-test fixture: tests/fixtures/$fx"; missing_fx=1; }
done
[ "$missing_fx" -eq 0 ] && ok "all smoke-test fixtures present"

# --- context-audit wiring: context is injected as binding truth, so it must be audited ---
n=0
grep -q 'context-audit' "$ROOT/skills/setup/SKILL.md" \
  || { fail "setup/SKILL.md: does not run context-audit after scaffolding/edits"; n=1; }
grep -q -- '--stamp' "$ROOT/skills/setup/SKILL.md" \
  || { fail "setup/SKILL.md: context-audit must be run with --stamp"; n=1; }
for s in tech-design sdd-design prd-edd; do
  grep -q 'context-audit' "$ROOT/skills/$s/SKILL.md" \
    || { fail "$s/SKILL.md: does not run context-audit before composing"; n=1; }
  grep -qiE 'do not cite .*(flagged|finding)' "$ROOT/skills/$s/SKILL.md" \
    || { fail "$s/SKILL.md: must forbid citing audit-flagged claims"; n=1; }
done
[ "$n" -eq 0 ] && ok "context-audit wired into setup + design stages"

# --- branch freshness gate: PROJ-57 authored+approved requirements on a tree 289 commits stale ---
n=0
for s in init sdd-init requirements sdd-requirements prd-init prd-refine; do
  f="$ROOT/skills/$s/SKILL.md"
  grep -q 'git rev-list --left-right --count' "$f" \
    || { fail "$s/SKILL.md: no branch freshness check (rev-list --left-right --count)"; n=1; }
  grep -qE 'behind.*30|30.*behind' "$f" \
    || { fail "$s/SKILL.md: no explicit behind-threshold (30) with a user gate"; n=1; }
done
[ "$n" -eq 0 ] && ok "branch freshness gate present at init + requirements (both suites)"

# --- next-step hand-off: every stage ends by telling the user the exact next command ---
# The command must appear INSIDE the "### Next step" body, not merely somewhere in the file —
# `$nextcmd` legitimately shows up elsewhere (frontmatter descriptions, STATUS lines, prior-stage
# prose) for most of these skills, which would make a whole-file grep pass even if the block
# itself were emptied to "TBD". Slice the body the same way test-shared-blocks.sh slices a marked
# block: from "### Next step" to the next heading of level <=3 (## or ###).
next_step_body() {
  awk '
    /^### Next step[[:space:]]*$/ { grab=1; next }
    grab && /^#{2,3} / { exit }
    grab { print }
  ' "$1"
}
n=0
while IFS='|' read -r skill nextcmd; do
  [ -n "$skill" ] || continue
  f="$ROOT/skills/$skill/SKILL.md"
  grep -q '### Next step' "$f" || { fail "$skill: no '### Next step' hand-off"; n=1; continue; }
  body="$(next_step_body "$f")"
  [ -n "$body" ]               || { fail "$skill: '### Next step' body is empty"; n=1; continue; }
  printf '%s\n' "$body" | grep -qF "$nextcmd" \
                                || { fail "$skill: '### Next step' body does not name $nextcmd"; n=1; }
done <<'EOF'
setup|/eureka:sdd-init
init|/eureka:requirements
sdd-init|/eureka:sdd-requirements
requirements|/eureka:tech-design
sdd-requirements|/eureka:sdd-design
tech-design|/eureka:implement
sdd-design|/eureka:sdd-tasks
sdd-tasks|/eureka:sdd-implement
implement|/eureka:verify
sdd-implement|/eureka:sdd-verify
verify|/eureka:verify-fix
sdd-verify|/eureka:sdd-verify-fix
verify-fix|/eureka:verify
sdd-verify-fix|/eureka:sdd-verify
prd-init|/eureka:prd-refine
prd-refine|/eureka:prd-stories
prd-refine|/eureka:prd-publish
prd-stories|/eureka:prd-edd
prd-stories|/eureka:prd-publish
prd-edd|/eureka:prd-plan
prd-edd|/eureka:prd-publish
prd-plan|/eureka:prd-implement
prd-implement|/eureka:prd-implement
prd-implement|/eureka:prd-verify
prd-verify|/eureka:prd-verify-fix
prd-verify-fix|/eureka:prd-verify
prd-verify-fix|/eureka:prd-implement
prd-publish|/eureka:prd-edd
setup|/eureka:prd-init
EOF
[ "$n" -eq 0 ] && ok "every stage SKILL carries a Next step hand-off"

# ---- proof levels: every gating reviewer prompt carries the block, and no output section still
#      counts every P0/P1 (that contradiction let an L2 lead block an sdd stage) ----
n=0
for f in "$ROOT"/skills/prd-*/prompts/review*.md "$ROOT"/skills/sdd-*/prompts/review*.md "$ROOT"/skills/*-verify/prompts/independent.md "$ROOT"/skills/*-verify/prompts/reverify.md "$ROOT"/skills/*-verify/prompts/cross_read.md; do
  [ -f "$f" ] || continue
  grep -q '<!-- shared:proof-level -->' "$f" || { fail "${f#$ROOT/} has no proof-level block"; n=$((n+1)); }
  grep -qE 'BLOCKERS: <(P0\+P1|number of|integer count>|count of P0 \+ P1>)' "$f" && { fail "${f#$ROOT/} counts BLOCKERS without the proof rule"; n=$((n+1)); }
done
[ "$n" -eq 0 ] && ok "every gating reviewer prompt has the proof-level block and a proof-aware BLOCKERS line"

exit $rc
