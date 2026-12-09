---
name: design-run
description: Produces a grounded tech design and small independent testable units with computed parallel/sequential waves, mechanical checks, and a capped 1–2 round review. Use after requirements are clear. Do not use for writing production code.
disable-model-invocation: true
---

# design-run

**Level:** bigger skill.
**Profile:** Balanced by default (`--profile fast|balanced|strict`, see `modules/profiles.md`; `--reviewers <list>`).

## Goal
Turn a clear requirement into a concise, code-grounded `outputs/design.md` and small independently testable `outputs/units/unit-NN.md` files that the implement step can run sequentially or in parallel.

## Invariants
- Read the upstream requirement and real repo code before proposing any design. Never invent files, types, or schema.
- **No forced strawmen:** if one design is obviously best, recommend it directly and spend 1–2 lines explaining why alternatives do not fit. Compare 2–3 options only when a real fork exists.
- Run `bin/design-tool check --feature-dir <F> --write-waves` before any model review. Fix mechanical errors at 0 token cost.
- **Keep main chat clean:** when started in the main session, dispatch ONE isolated subagent to run this workflow and return only the summary/receipt (no round-by-round chatter). Inside a subagent, run in place. Never write production code or commit.
- Stop for explicit user sign-off, then run `bin/design-tool approve` to export tasks and print the next command (with `--auto`, auto-approve when gates and review pass cleanly).

## Workflow
1. **Prep.** Run `bin/design-tool prep --feature-dir <F> [--repo <path>]`. Read the upstream requirement and real code paths it touches. If `context_audit` reports findings, verify those paths directly in the repo. Run a throwaway scratch probe in `/tmp` (or read-only) for any empirical unknown (runtime, timing, library quirk). Never debate or ask the user what a 10-line run settles.
2. **Lock approach (only on a real fork).** Skip if one approach is obviously best. Otherwise compare 2–3 concrete options on interface depth, blast radius, testability, and risk with your recommendation (on `strict`, optionally use `modules/design/design-it-twice.md`). Confirm the pick before writing units.
3. **Write design and testable units.** Follow `modules/design/design-template.md`. Lock complete `Consumes`/`Produces` signatures, defaults, and formats first (never use `...` placeholders). Maximize Wave 1 parallelism by separating independent caller hooks from new storage or logic. Preserve backward compatibility, state concurrency rules, list concrete test cases per unit, and give every unit a `Verify` command.
4. **Mechanical gate.** Run `bin/design-tool check --feature-dir <F> [--repo <path>] --write-waves`. Fix every failure until `PASS`. On `--profile fast` (or a 1–2 file obvious change), skip step 5 and go to step 6.
5. **Review loop (max 2 rounds; severity per `modules/review/severity.md`).**
   - Reviewers: `balanced` uses `codex`; `strict` uses `codex,fable` in parallel (`--reviewers` overrides).
   - **Round 1:** run `/eureka:review-round` (`lens: design`, `round: 1`, `reviewers: <list>`, `stage_dir: <F>/history/design-review`). Pass `target: doc:<F>/outputs/design.md`, `target: plan:<F>/outputs/units`, `purpose: "verify design grounding, unit interfaces, and requirement coverage"`, `standard: modules/design/design-template.md`, `context: <upstream requirement files>`, and `repos: primary=<repo>`.
   - **Questions first:** if `Q > 0`, pause and ask the user even on `GATE: pass`. Apply each answer, record it in `round-(N+1)/changes.md` and `decisions`, and check for open `P0`/`P1`. On `GATE: pass`, verify any `L1`/`L2` `P1` leads before step 6.
   - **Triage and revise:** verify every open `P0`, `P1` (any proof level), and `question` against real code. Fix valid findings without bloating prose. Write `- [<id>] FIXED|DISPUTED — <file:line or summary>` in `<F>/history/design-review/round-(N+1)/changes.md`, then run `bin/design-tool check --feature-dir <F> --write-waves`.
   - **Round 2 (delta only):** re-run `/eureka:review-round` (`round: 2`) for every reviewer that had an open `P0`, `P1` (any proof level), or `question` in Round 1. Skip reviewers that passed clean. If still open after Round 2, stop and show the 1–2 disputed items. Ask the user to fix, override and sign off, or run one final round.
6. **Sign-off and handoff.** Present the design summary, computed sequential/parallel waves, and any non-blocking `P2` follow-ups. After explicit user approval (or automatically with `--auto` when gates and review pass with zero open `Q`/blockers), run `bin/design-tool approve --feature-dir <F> [--repo <path>]` and print its `next:` command.

## Stop conditions
- Missing upstream requirement or ambiguous product scope: ask the user once and stop.
- Reviewer unavailable or rate-limited: report status honestly; never count an unrun reviewer as pass.
