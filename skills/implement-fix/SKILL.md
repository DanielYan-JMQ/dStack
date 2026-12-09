---
name: implement-fix
description: Fixes accepted findings from verify-run or qa-room reports with test-first regression coverage and itemized dispositions for scoped re-verify. Use between verify-run cycles. Do not use for new features or read-only reviews.
disable-model-invocation: true
---

# implement-fix

**Level:** bigger skill.
**Profile:** Balanced by default (`--profile fast|balanced|strict`, see `modules/profiles.md`).

## Goal
Fix accepted findings from `outputs/verify-report.md` (or `--report outputs/qa-report.md`) with minimal root-cause edits and test-first coverage. Leave an itemized commit ready for scoped `verify-run`.

## Invariants
- **Keep main chat clean:** user triage stays in main chat; edits and test runs execute in ONE isolated subagent. Inside a subagent, run in place.
- **1-to-1 Proof-to-Test coverage, test-first:** write failing tests *before* editing production code (one red run, no revert round-trip). Cover every trigger, surface (library and CLI), and invariant (byte-unchanged targets, zero leftover temp files) from each finding's `Proof:` and `Impact:`. Call real public APIs and factor repeated assertions into one shared helper.
- **Reuse and fix the failure family:** reuse existing non-baseline test files, helpers, and base fixtures; keep production comments brief and why-only (zero comment noise). Check enclosing code for defensive edge cases of the same bug (such as `null` defaults or cleanup error masking) without drifting out of scope.
- **No silent drops:** account for every `F-N` in `outputs/fix-log.md` (`FIXED` with exact `file:line`, `DEFERRED` -> `outputs/follow-ups.md`, `REJECTED` -> `inputs/verify.md`). Record the native test command, before/after counts, and baseline check, then pass `bin/verify-tool fix-gate --test-cmd "<cmd>" --commit`.

## Workflow
1. **Prep and triage.** Run `bin/verify-tool fix-prep --feature-dir <F> [--repo <path>] [--report <path>]`. On `balanced`/`strict`, show a compact triage table (`Accept all P0/P1` or `Override F-N: fix|defer|reject`) and record `DEFERRED`/`REJECTED` items. On `fast` or `--auto`, accept all `L3+` proven `P0`/`P1` findings directly (and defer non-blocking `P2`s to `outputs/follow-ups.md`).
2. **Test-first red, then minimal green fix.** Add regression tests covering every trigger, surface, and invariant in the report, reusing existing fixtures and one shared error-assertion helper. Run the native suite once to confirm red, apply minimal surgical fixes without editing baseline tests, and re-run to green. Write `outputs/fix-log.md` with exact `file:line` citations, native `File Class.method` names (never pytest `::` on `unittest`), and before/after test counts.
3. **Profile-scaled review (`strict` only).** Run 1 round of `/eureka:review-round` (`lens: code`, `target: diff:<pre_fix_ref>..HEAD`) before committing.
4. **Gate and handoff.** Run `bin/verify-tool fix-gate --feature-dir <F> [--repo <path>] --test-cmd "<cmd>" --commit` until `PASS`, then return the fix commit SHA, disposition summary, and next `verify-run` step.
