# Remediation plan — Agora Verify-Fix (agent A = Claude)

The user has **adjudicated** the consolidated review's findings in verify-fix and accepted some for
fixing (`FIX-PLAN`). Turn the **accepted** findings into **one implementation plan** that
`/eureka:implement` can execute unchanged, so they get fixed and re-reviewed by the normal loop instead
of dying in a document.

Write it to `outputs/implementation_plans/story-backend-implementation-plan-fix-NN.md` (`NN` = the
remediation cycle, `01` for the first).

## What goes in

- **P0 and P1 findings only.** They are what blocks. List P2s under "Not in this plan" so they are
  visible but do not expand scope.
- **Skip anything marked `(Disputed — …)`.** A dispute is unresolved between the reviewers, so there is
  no agreed fix to implement. Collect disputes into the "Needs a human decision" section instead.
- **Skip anything ratified in `inputs/verify.md`** as an intentional deviation or out of scope. If such
  an item reached the merged review, that is a merge defect, not work.
- **Fix the defect, do not redesign.** The smallest change that closes the finding. If a finding can
  only be closed by changing required behaviour, do NOT invent it — record it under "Needs a human
  decision" and, if it contradicts an approved artifact, raise it with `amend --class scope-change`.
- **Rejected alternatives.** For each fix you design, the credible alternatives you did NOT
  choose, and the concrete reason each is worse — grounded in this codebase (name the files
  and behaviors), not generalities. In PROJ-57 this section did more work than the task list:
  it is what stopped the implementer "improving" on the design and re-introducing the unsafe
  obvious fix.

## Format — the same structure implement already consumes

```
# Plan fix-NN: Remediation from code review (cycle NN)

**Scope:** Close the open P0/P1 findings in `outputs/code_review_final.md` (cycle NN). One sentence.

**Not in this plan:** <the P2 findings, listed; any disputed items; anything ratified in inputs/verify.md>

#### Distilled Context
For EACH finding being fixed, copy it verbatim — do not summarise:
- **[P0|P1] <finding title>** — `<repo-label>:<file>:<line>` — <the finding text as merged> —
  <the fix the review suggested>
Plus any schema/validation/API detail the fixer needs, and the project conventions that apply.

#### Rejected alternatives

At least two credible alternatives, each with the concrete, codebase-grounded reason it is
worse. "None considered" is not acceptable when this plan closes a P0/P1.

#### Tasks
- [ ] <specific change> — **closes:** [P0] <finding title>
(every task names the finding it closes; every P0/P1 finding is closed by at least one task)

#### Files to Create / Modify
| File | Action | Key details |
|------|--------|-------------|

#### Validation Rules (for request classes)
<or "None — this plan changes no request validation.">

#### API Endpoints
| Method | Route | Controller method | Auth | Notes |
<or "None — this plan changes no endpoints.">

#### Hand-off to Next Plan
None — this is a remediation plan. After it lands, re-run `/eureka:verify`.
```

## Also report to the orchestrator

- **Coverage:** every P0/P1 finding maps to at least one task. Name any finding you could **not** turn
  into a task and why — an uncovered P0 must never be silently dropped.
- **Needs a human decision:** disputed findings, and any finding whose fix would change required
  behaviour.
- **Counts:** P0/P1 closed by this plan, P2 deferred, disputes outstanding.
