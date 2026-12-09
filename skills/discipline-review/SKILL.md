---
name: discipline-review
description: Audits a skill for bloat, reuse, primitive fit, cost, and speed against modules/discipline/standard.md, with optional blinded eval. Use when reviewing or trimming a SKILL.md. Do not use for code review.
disable-model-invocation: true
---

# discipline-review

**Level:** bigger skill.
**Profile:** Balanced (single agent by default; `--eval` delegates to `/eureka:discipline-eval`).

## Goal
Find what to delete, move into a script or hook, or simplify in a target skill. Aim to beat a raw prompt at lower token cost and latency.

## Invariants
- Run `skill-lint` first. Do not repeat checks the linter already covers.
- Read `modules/discipline/standard.md` and the full target `SKILL.md` before judging.
- Bias toward deletion. Keep only prose that changes a concrete agent decision.
- Edit nothing until the user approves the proposal. Never commit or push.

## Arguments
- `<skill>`: optional skill name (`fix`) or path to a `SKILL.md`. If omitted, inspect the skill mentioned in the current chat or modified under `skills/` in `git status`. Ask once if more than one candidate is ambiguous.
- `--eval "<task>"`: optional. After the audit, run a blinded 2-arm check (skill vs. raw prompt) on one real task.

## Workflow
1. **Resolve target and lint.** Pick the named skill, or the skill active in this session or dirty in `skills/`. Run `skill-lint <target>` and record line count, description size, hop depth, shared blocks, and every warning or failure.
2. **Audit five judgment questions** against `modules/discipline/standard.md`:
   - **Reuse and primitive fit:** Is this skill reusable, or single-caller plumbing? Which steps belong in a hook, lint, or `bin/` script instead of markdown?
   - **Archetype and freedom:** Which archetype fits? Where does the skill micromanage high-freedom judgment or leave fragile steps as prose?
   - **Cost and speed:** How many serial turns, subagents, or review rounds does the default path force? Does a small input have a fast escape hatch?
   - **Deletion pass:** Which lines can be deleted with zero behavior loss (history, war stories, duplicated rules, basics Claude knows, negative lists replaceable by one positive example)?
   - **Trigger and done bar:** Is the description crisp and non-overlapping? Is the done condition observable?
3. **Report and stop.** Present:
   - Lint output summary.
   - Moves to code (hooks or `bin/` scripts).
   - Deletion-first trim plan with exact sections and line counts (`before -> after`).
   - Verdict: `keep`, `trim`, or `collapse into script or parent`.
   Wait for the user's approval before editing any file.
4. **Apply (only after approval).** Edit the approved files, follow `modules/document/standards/writing-rules.md`, and re-run `skill-lint <target>` plus `./tests/test-plugin-structure.sh`. If the skill shrank below its ratchet in `tests/skill-lint-baseline.json`, tighten the baseline with `bin/skill-lint --write-baseline tests/skill-lint-baseline.json`.

## Optional `--eval` mode
Run only when `--eval "<task>"` is passed. Delegate to `/eureka:discipline-eval <skill> "<task>"`, which follows `modules/discipline/eval-guide.md` and returns the blinded scorecard, telemetry, defect autopsy, and verdict.

## Stop conditions
- Target file does not exist: report and stop.
- Skill passes `skill-lint` with zero warnings and no judgment cuts survive: report `keep` in under 10 lines and stop.
