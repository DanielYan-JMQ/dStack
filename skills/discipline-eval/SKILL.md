---
name: discipline-eval
description: Runs one blinded 2-arm A/B eval of a skill vs. a raw agent via bin/eval-tool, recording speed, tokens, /30 scores, and downstream build proof. Do not use for production unit tests.
disable-model-invocation: true
---

# discipline-eval

**Level:** small skill.
**Profile:** Balanced (2 parallel CLI worker arms + 1 blind judge; never edits repo skills).

## Goal
Measure empirically whether a target skill beats a raw agent on accuracy, speed, and cost. Return a blinded `/30` scorecard, speed/token telemetry, optional downstream build proof, and dual `file:line` defect autopsy.

## Invariants
- Follow `modules/discipline/eval-guide.md` for blinding, matched compute budgets, topology parity, and promote rules.
- Use `bin/eval-tool` for neutral workspaces (`prep`), timed/logged runs (`run`), path scrubbing and leak checks (`blind`), and deterministic verdicts (`report`).
- Match model, effort, and subagent topology across arms. Run single-pass modes (such as `--profile fast`) first.
- Never leak arm names to the judge, edit repository skills, or commit scratch fixtures.

## Arguments
- `<skill>`: target skill name or path to `SKILL.md`.
- `<task>`: realistic repo scenario or fixture path, plus 2 frozen domain criteria.

## Workflow
1. **Freeze bar and isolate.** Freeze deliverables, objective checks, and 2 domain criteria (added to the 4 universal criteria in `modules/discipline/eval-guide.md`). Run `bin/eval-tool prep --repo <repo> --out <work> --skill <skill> [--strip-module <mod>]`.
2. **Run both arms with telemetry.** Run `bin/eval-tool run --work <work> --prompt-1 <p1> --prompt-2 <p2> --preset <preset> --parallel` to record `wall_sec`, `out_bytes`, `tokens`, and `calls.jsonl` in `<work>/metrics.json`. Audit logs for skill isolation.
3. **Grade deterministically first.** Run tests, linters, or checkers on both workspaces. Stop early if objective checks settle every dimension.
4. **Blind, judge, and verify downstream.** Run `bin/eval-tool blind --ws1 <work>/ws-1 --ws2 <work>/ws-2 --rel <subpath> --out <blind> --exclude-file spec.md --labels X,Y --skill <skill>` (`P,Q` on re-runs). Dispatch an independent stronger judge for `/30` scores and dual defect autopsy. For planning/design skills, verify at least one parallel wave on isolated downstream builders.
5. **Report verdict.** Run `bin/eval-tool report --key <blind>.key.json --metrics <work>/metrics.json --score X=<n> --score Y=<n>` (with `--downstream` and `--rework` when tested). Present the scorecard, upfront vs. end-to-end cost note, defect autopsy, and verdict.

## Stop conditions
- `bin/eval-tool blind` reports a leak: fix scrubbing and re-blind before judging.
- Objective checks already prove a clear win or loss: report early and skip prose judging.
