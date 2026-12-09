---
name: implement-run
description: Runs an approved design wave by wave in an isolated orchestrator subagent with CLI workers, gates, and code review. Use after design approval. Do not use for writing designs or one-line edits.
disable-model-invocation: true
---

# implement-run

**Level:** bigger skill.
**Profile:** Balanced by default (`--profile fast|balanced|strict`, see `modules/profiles.md`; `--commit off|ask|wave`, `--serial`, `--only <ids>`).

## Goal
Turn an approved feature design (`outputs/design-approved.json` or `outputs/units/`) into verified, reviewed code wave by wave without polluting the main chat context.

## Invariants
- **Keep main chat clean:** when started in the main session, dispatch ONE implementation-orchestrator subagent to run this workflow and return only the final summary or a real stop escalation. Inside a subagent, run in place.
- **CLI workers for scale:** inside the orchestrator subagent, dispatch unit workers via shell (`bin/run-model.sh` or `bin/claude-dispatch`, invoking `/eureka:implement-unit`) and reviewers via `/eureka:review-round`. On `fast` with `<= 2` pending units, run `/eureka:implement-unit` inline.
- **No silent commits:** workers never commit. Only the orchestrator commits per wave via `bin/implement-tool commit-wave` when `--commit wave` (or after user confirmation on `--commit ask`). Default is `--commit off`.
- **Rulings over stalls:** never pause to ask "should I continue?". Record reversible choices via `bin/implement-tool ruling` and stop only for unmet `unit-00` prerequisites, `BLOCKED`/`NEEDS_CONTEXT` workers, destructive/external actions, or stalled review loops.

## Workflow
1. **Prep and resume.** Run `bin/implement-tool prep --feature-dir <F> [--repo <path>] [--profile <P>] [--commit <M>] [--serial] [--only <ids>]`. Read only the compact output and `build-state.json` summary. If `unit-00.md` exists, verify its prerequisites read-only and stop if any are unmet.
2. **Execute each pending wave in order.**
   - Run `bin/implement-tool mark --feature-dir <F> --wave <N> [--repo <path>]`.
   - Dispatch all units in Wave `N`: in parallel background CLI calls when `mode == parallel`, or one by one when `sequential` / `--serial`. Collect `<= 15`-line receipts only.
   - If any worker returns `BLOCKED` or `NEEDS_CONTEXT`, log the state and stop with the exact blocker for the user.
   - Run `bin/implement-tool gate --feature-dir <F> --unit <id>` for each unit (if not already green) and then `bin/implement-tool wave-gate --feature-dir <F> --wave <N> [--verify-cmd "<full-suite>"]`. Fix any cross-unit breakage before advancing.
3. **Coverage gap closure (when configured).** After all waves pass, run `bin/implement-tool coverage --feature-dir <F> --allow-unconfigured`. If coverage fails, dispatch `/eureka:implement-coverage` to close uncovered branches before final review.
4. **Foundation-wave code review (`strict` only).** `fast` and `balanced` skip mid-build LLM review (`verify-run` owns whole-branch code review). When `wave-gate` reports `review_due=true` on a `strict` foundation wave, run `/eureka:review-round` (`lens: code`, `target: doc:<F>/history/implement/wave-<N>/diff.md`, `standard: <F>/outputs/design.md`, `repos: primary=<repo>`), cap at 1–2 delta-only rounds (`P0`/`P1` at `L3+` gate), fix valid blockers, and re-run `wave-gate`.
5. **Optional wave commit.** If `--commit wave` (or user approves `--commit ask`), run `bin/implement-tool commit-wave --feature-dir <F> --wave <N>` on a non-main branch.
6. **Final summary.** Run `bin/implement-tool status --feature-dir <F>`. Report completed waves, verified tests, coverage, commits, and recorded `Ruling:` entries. End with what was skipped or not checked (with risks) and the next step.
