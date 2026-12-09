---
name: verify-run
description: Runs read-only final branch verification against requirements, real tests, and proof-gated code review (L1-L5), scaling via fast/balanced/strict. Use after implement-run before merge. Do not use for writing fixes or product QA.
disable-model-invocation: true
---

# verify-run

**Level:** bigger skill.
**Profile:** Balanced by default (`--profile fast|balanced|strict`, see `modules/profiles.md`).

## Goal
Produce an evidence-backed, read-only `outputs/verify-report.md` with requirement coverage, measured test runs, proof-gated findings (`L3+`), and an unambiguous `APPROVED` or `NEEDS REVISION` verdict.

## Invariants
- **Keep main chat clean:** when started in the main session, dispatch ONE isolated subagent to inspect the diff, run tests/probes, and write the report. Return only the verdict, blocker summary, and report path. Inside a subagent, run in place.
- **Read-only always:** never edit production or test files; write only inside `docs/agora/<feature>/outputs/`.
- **Prove before blocking:** read enclosing functions and callers (`L3`) or run disposable read-only probes (`L4`) before raising any `P0`/`P1`. Put `L1`/`L2` leads under `## Needs proof`.
- **Verify mechanically:** run `bin/verify-tool check --feature-dir <F> [--repo <path>]` until `PASS` before returning.

## Workflow
1. **Prep and scope.** Run `bin/verify-tool prep --feature-dir <F> [--repo <path>] [--base <ref>] [--since <ref>]`. Read `outputs/verify-meta.json`, upstream `requirement.md`/`design.md` (if present), and `inputs/verify.md` (ratified deviations/OOS).
2. **Inspect and run real checks.** Run the repo's native test command and capture exact exit codes and counts. Follow `modules/verify/verify-template.md`: trace every `REQ-N` in code, inspect full enclosing functions around changed hunks, and run read-only `L4` probes on suspected defects. In `reverify` mode, verify named prior findings and check only the fix diff for regressions.
   - **Frontend auto-check (when `frontend_surface.detected` is true):** run detected `typecheck_cmd` and `build_cmd` in every profile. On `balanced` and `strict` (or when proving a UI bug), exercise the changed UI in a real browser using this ladder: (1) `/eureka:drive-run` if `drive_skills` exist, (2) project Playwright (`e2e_cmd` / Playwright MCP), (3) `bin/ui-probe --url <url> --serve "<cmd>" --steps '<json>' --screenshot /tmp/<slug>.png` (batch flows into 1–2 runs; check `--help` for step actions) — assert 0 `console.error`, 0 uncaught `pageerror`, 0 failed HTTP 4xx/5xx requests, verify reload persistence, and inspect the screenshot. If browser verification is skipped or unavailable, record `Not checked: live browser render (<reason>)` in `## Needs proof`.
3. **Profile-scaled outside review (`balanced` / `strict`).**
   - On `fast`, skip outside reviewers.
   - On `balanced`, run 1 round of `/eureka:review-round` (`lens: code`, `target: diff:<base>..HEAD`). Verify every external `file:line` and enclosing block before adopting it.
   - On `strict`, run 2-reviewer `/eureka:review-round` (`code` + `security`) and resolve disagreements against real code.
4. **Write report and pass mechanical gate.** Write `outputs/verify-report.md` per `modules/verify/verify-template.md`, run `bin/verify-tool check --feature-dir <F> [--repo <path>]`, and fix every structural or citation error until `PASS`. Return the verdict, blocker count, and report path.
