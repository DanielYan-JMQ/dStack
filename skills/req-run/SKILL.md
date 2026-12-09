---
name: req-run
description: Turns a raw request or ticket into a code-grounded requirement brief with REQ-N acceptance checks and plain-language owner decisions. Use before design-run. Do not use for writing designs or production code.
disable-model-invocation: true
---

# req-run

**Level:** bigger skill.
**Profile:** Balanced by default (`--profile fast|balanced|strict`, see `modules/profiles.md`).

## Goal
Produce a concise, code-grounded `outputs/requirement.md` (`REQ-1..N`) and plain-English `outputs/questions.md` ready for `design-run`, keeping the main chat clean.

## Invariants
- **Keep main chat clean:** when started in the main session, dispatch ONE isolated subagent to read the repo, run baseline tests, and write the brief. Return only the open decisions or final summary. Inside a subagent, run in place.
- **3-way split:** look up code facts yourself; route empirical/runtime unknowns to `design-run` probes; ask the user ONLY genuine product/behavior decisions.
- **No stubs, no broken constraints:** never recommend a no-op stub that strips core user value, and never recommend breaking an explicit constraint in the request.
- **Verify mechanically first:** run `bin/req-tool check --feature-dir <F> [--repo <path>]` and fix every error before any review or user dialog. Never edit production code.

## Workflow
1. **Prep and ground.** Run `bin/req-tool prep --feature-dir <F> [--repo <path>] [--source <file>]`. Read the raw request and every repo file it touches (callers, tests, persistence, CLI). Run the real baseline test command so test counts and commands are measured, not guessed.
2. **Write brief and decisions.** Follow `modules/requirement/req-template.md`. Run the silent 6-area risk scan, cite exact inline `path:line` bounds, and write concrete numerical `REQ-N` checks in `## Done when`. List plain-English blocking decisions in `outputs/questions.md` (skip questions on pure internal refactors with zero user-facing change).
3. **Mechanical gate.** Run `bin/req-tool check --feature-dir <F> [--repo <path>]`. Fix every error (missing sections, bad `path:line`, placeholders, jargon, dangling `assumes Q-N`) until `PASS`.
4. **Profile-scaled review (`strict` only).** On `--profile strict`, run 1 round of `/eureka:review-round` (`lens: standard`, `standard: modules/requirement/req-template.md`) before showing the user.
5. **Decision dialog and handoff.** On `--profile fast` (or headless draft), stop with `Status: draft` and report the open decisions. Otherwise present `outputs/questions.md` (`Accept all / Change Q-N`; switch to plain text on freeform input), record settled provenance (`chose X over Y; <reason>`), set `Status: ready`, re-run `req-tool check`, and print the `design-run` next step.
