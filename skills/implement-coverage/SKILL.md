---
name: implement-coverage
description: Closes uncovered lines and branches reported by the project's coverage tool in a bounded 3-round test-only loop. Use after implementing code when coverage falls short. Do not use for writing features or refactoring production logic.
disable-model-invocation: true
---

# implement-coverage

**Level:** small skill.

## Goal
Bring test coverage to the project's configured bar (e.g., 100%) by adding real behavioral tests for exact uncovered lines without gaming metrics.

## Invariants
- Never edit production code during coverage closure (`--tests-only` enforces this mechanically).
- Never add coverage-ignore pragmas (`# pragma: no cover`, `istanbul ignore`, `v8 ignore`, `@codeCoverageIgnore`) or delete guards to fake coverage.
- Never write assertion-free execute-only tests; every new test must assert real observable behavior.
- Never commit, never push, and never ask the user questions.

## Workflow
1. **Measure baseline.** Run `bin/implement-tool coverage --mark [--feature-dir <F>] [--repo <path>] [--coverage-cmd "<cmd>"]`. If it prints `PASS` (or `SKIP` with `--allow-unconfigured`), stop immediately with zero edits.
2. **Inspect exact gaps.** Read only the uncovered `file:lines` reported in the coverage output and open those enclosing blocks.
3. **Close gaps (max 3 rounds).**
   - Add minimal, behavioral tests targeting the uncovered branches and error paths.
   - If a branch is genuinely dead or unreachable, do not touch production code. Stop and report `DEAD_BRANCH` with the exact `file:line`.
   - Re-run `bin/implement-tool coverage --tests-only [--feature-dir <F>] [--repo <path>] [--coverage-cmd "<cmd>"]`. Repeat until `PASS` or 3 rounds.
4. **Return receipt (`<= 12` lines).** Report `STATUS: PASS | DEAD_BRANCH | BLOCKED`, test files edited, coverage command result, any unreachable lines, and `NOT_CHECKED:`.
