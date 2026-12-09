# Remediation steps — prd Verify-Fix (agent A = Claude)

The user has **adjudicated** the consolidated review's findings and accepted some for fixing
(`FIX-PLAN`). Turn the **accepted** findings into **fix steps** that `/eureka:prd-implement` runs
unchanged, so they get fixed, reviewed and committed by the normal loop.

Write one file per repo that needs a change: `outputs/plan/step-fix-N.md` (`N` continues the
existing fix numbering). A fix that needs both repos is two fix steps, and the consumer's fix step
depends on the owner's (`**Depends on:** ST-fix-1`) — backend first, as in the main plan.

## What goes in

- **Every finding the user accepted as FIX-PLAN** (the `## Accepted for fixing — cycle N` list in
  `inputs/verify.md`) — including a P2 the user chose to fix. Other P2s go under "Not in this step" so
  they are visible but do not expand scope.
- **Skip anything marked `(Disputed — …)`** — there is no agreed fix. Collect disputes under "Needs a
  human decision" in your report instead.
- **Skip anything ratified in `inputs/verify.md`** as an intentional deviation or out of scope.
- **Fix the defect, do not redesign.** The smallest change that closes the finding. If a finding can
  only be closed by changing required behaviour, do NOT invent it — report it; the orchestrator
  routes it through `amend --class scope-change`.
- **Rejected alternatives.** For each fix, at least two credible alternatives you did NOT choose and
  the concrete, codebase-grounded reason each is worse. "None considered" is not acceptable for a
  P0/P1 fix.

## Format — the step format `/eureka:prd-implement` already consumes

```
### Step fix-N: Remediation — <short title>

**Repo:** <label>
**Depends on:** None | ST-fix-M
**Delivers:** <the S-N.AC-M ids the fix restores, or none>
**Implements:** none
**Consumes:** <API-N if the fix is on the consumer side, else none>
**Size:** S | M
**Flags:** <as in the plan>
**Not in this step:** <P2 findings; disputed items; anything ratified>
**Commit message:** fix(<scope>): <summary, ≤ 72 characters>

#### Distilled Context
For EACH finding being fixed, copy it verbatim — do not summarise:
- **[P0|P1] <finding title>** — `<repo-label>:<file>:<line>` — <the finding text> — <the suggested fix>
Plus the contract text, schema or rule the fixer needs.

#### Rejected alternatives
- <alternative> — <why it is worse, citing files and behaviour>
(at least two per fix)

#### Tasks
- [ ] <specific change> — **closes:** [P1] <finding title>
(every task names the finding it closes; every accepted P0/P1 is closed by at least one task)

#### Files to Create / Modify
| File | Action | Key details |
|------|--------|-------------|

#### Tests & Verification
- <the regression test that fails before the fix and passes after> · <the repo's test command>

#### Hand-off
None — a remediation step. After it lands, re-run `/eureka:prd-verify`.
```

## Also report to the orchestrator

- **Coverage:** every accepted P0/P1 maps to at least one task. Name any finding you could not turn
  into a task and why — an uncovered P0 must never be silently dropped.
- **Needs a human decision:** disputed findings, and any fix that would change required behaviour.
