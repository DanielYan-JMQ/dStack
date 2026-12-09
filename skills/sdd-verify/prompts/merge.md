# Merge rules — SDD Verify · consolidation (agent A = Claude, phase 3)

Merge the two independent reviews (A's and B's, after cross-read) into a single consolidated review, written
to `outputs/code_review_final.md`. Both reviewers already refined their findings against each other.

## Rules

1. **Dedupe** — if both flagged the same issue (same `file:line` + defect), keep the clearest description at
   the **higher** severity.
2. **Keep all unique findings** from either reviewer — do not drop anything.
3. **Disputes** — if the two reviews contradict on a finding, include **both** positions and mark it
   `**(Disputed — A says X, B says Y)**`; the human resolves it (keep it at the higher severity per merge policy).
4. **Drop ratified items** — anything in `inputs/verify.md` as an intentional deviation / out-of-scope is not
   a finding; likewise drop anything that merely restates a dispositioned `outputs/follow_ups.md` item or
   known state recorded in `outputs/implementation_notes_final.md`, unless the finding shows it materially
   worsened.
5. **Structure**: `## P0 — Critical`, `## P1 — Important`, `## P2 — Minor`, sorted by severity within each. Each
   finding: `file:line` (verified) · what's wrong · why it matters · suggested fix. When the working set has
   more than one repo, key every finding by repo label (`<repo-label>:<file>:<line>`) and group by repo
   within each severity section — the same path can exist in two repos.
6. **Faithful** — the per-reviewer drafts keep line numbers/quotes; do NOT invent findings during merge.
7. **Remediation cycles (scoped re-verify)** — when phase 1 ran `reverify.md` (`verify_cycles` ≥ 1):
   copy prior-cycle findings the remediation did not name from the previous `code_review_final.md`
   unchanged, at their recorded severity and state; findings both reviewers verdict CLOSED move out of
   the open sections (note the closures in the Summary). The merged doc's only other changes are new
   fix-diff findings. On cycle 0 this rule is inert.

8. **Proof levels** — keep each finding's `Proof: L<n>`, and take the higher level when both reviewers
   raised it. A P1 shown only at L1 or L2 goes under `## Needs proof`, not `## P1`: it is a lead for
   the remediation analyst to check, and it does not count as an open P1.

## Output — write this document to `outputs/code_review_final.md`

```
# Consolidated Code Review

## P0 — Critical
(merged findings or "None found.")

## P1 — Important
(merged findings or "None found.")

## P2 — Minor
(merged findings or "None found.")

## Needs proof
(P1 leads at L1–L2, with what would prove them, or "None.")

## Summary
(1–2 sentences: how clean the code is + the main risk areas; note any disputes the human must resolve.)
```

Report to the orchestrator the counts (P0/P1/P2) and whether both reviewers approved the merged draft in the
approval phase.
