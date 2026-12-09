---
name: orchestrator
description: Single front door for raw requests or tickets. Runs upfront req-run Q&A once, then drives design-run, implement-run, verify-run, implement-fix, and optional isolated qa-room hands-free via stage-controller subagents.
disable-model-invocation: true
---

# orchestrator

**Level:** runner.
**Profile:** Balanced by default (`--profile fast|balanced|strict`, see `modules/profiles.md`).

## Goal
Take one or more raw inputs (prose, file, Jira, or ADO) through the unified flow. Run upfront Q&A once, then execute hands-free to verified code while keeping the main chat ultra-thin.

## Arguments
`/eureka:orchestrator <input>... [--profile fast|balanced|strict] [--qa] [--no-pause] [--pr] [--dry-run]`
- `--profile`: rigor level passed to every stage (`balanced` default).
- `--qa`: after `verify-run` approves, run isolated black-box `/eureka:qa-room` (reads only `outputs/requirement.md` + build).
- `--no-pause`: overnight best-effort mode; resolve conflicts with the safest default and log under `Unconfirmed assumptions`, stopping only on hard external or loop-cap blocks.
- `--pr`: push and open a PR after `VERDICT: APPROVED` (never merges or closes tickets).
- `--dry-run`: stage, group, print the feature plan, and stop without running stages.

## Invariants (Thin Main Session)
- **Pure flow controller:** hold only `<feature_dir>`, `<repo>`, flags, current stage, verify-fix cycle (`0..3`), and one `<= 10`-line receipt per finished stage.
- **Never read raw work in main chat:** never open source files, diffs, `design.md`, `unit-*.md`, `verify-diff.patch`, `review_*.md`, or round logs in this session.
- **One stage-controller subagent per stage:** dispatch each bigger skill inside its own isolated subagent; require it to return ONLY a compact receipt (status/verdict, paths, commit SHAs, counts, or escalation). No round-by-round chatter.
- **One planned human pause:** stop for user answers ONLY after `req-run` produces `outputs/questions.md`. After answers lock `Status: ready`, run hands-free.

## Escalation Checklist (The Only Mid-Flow Hard Stops)
Escalate to the user after `req-run` ONLY on these 4 triggers (otherwise the stage subagent investigates, probes, decides, logs a `Ruling:`, and keeps moving):
1. **Product contradiction:** two `REQ-N` rules conflict or a fix breaks an explicit constraint in `requirement.md`.
2. **Irreversible or external action:** destructive data/schema change, unapproved breaking contract, or external publish/push without `--pr`.
3. **Missing external prerequisite:** missing credentials, unavailable service, or unmet `unit-00` prerequisite.
4. **Loop cap reached with open `P0`/`P1` (`L3+`) blockers:** design review still blocked after Round 2, or `verify-run` still `NEEDS REVISION` after **3** remediation cycles.

On escalation, pause with only the 1–2 concrete blocking questions and recommendations; resume from the paused stage once answered.

## Workflow
1. **Stage and route.** Stage each input via `bin/source-fetch` (prose via a scratch `--text-file`, Jira via `--jira`, file via `--file`; ensure `docs/agora/.staging/` is gitignored). Group inputs separately unless clear evidence links them. On `--dry-run`, print the grouping table and stop. Run features one at a time:
   - Pure question (understand only, no code change) → dispatch `/eureka:doc-compose` and finish.
   - Pure defect (reproducible bug, no product ambiguity) → dispatch `/eureka:fix` and finish.
   - Feature or behavior change (default) → run Steps 2–6 below.
2. **Upfront requirements & Q&A.** Dispatch `/eureka:req-run` (`--profile <P>`) in an isolated subagent. Present `outputs/questions.md` to the user **once** (`Accept all / Change Q-N` or freeform). Pass the answers back to finalize `outputs/requirement.md` (`Status: ready`) and confirm `bin/req-tool check` passes.
3. **Autonomous design.** Dispatch `/eureka:design-run --auto --profile <P>` in an isolated subagent. Collect only its receipt (`outputs/design.md`, unit/wave counts, approved).
4. **Autonomous implementation.** Dispatch `/eureka:implement-run --profile <P> --commit wave` in an isolated subagent. Collect only its receipt (waves done, test/coverage counts, commit SHAs, one-line `Ruling:` notes).
5. **Verify ↔ Fix loop (max 3 cycles).**
   - Dispatch `/eureka:verify-run --profile <P>` in an isolated subagent.
   - If `VERDICT: APPROVED`, exit loop.
   - If `VERDICT: NEEDS REVISION` and cycles `< 3`, dispatch `/eureka:implement-fix --auto --profile <P>` in an isolated subagent, collect its receipt (commit SHA + dispositions), increment cycle, and dispatch `/eureka:verify-run --profile <P>` again (auto-scoped re-verify).
   - If still `NEEDS REVISION` after 3 cycles, escalate with `outputs/verify-report.md` and open blocker count.
6. **Optional isolated QA & final report.** If `--qa` is set, dispatch `/eureka:qa-room --profile <P>` in an isolated subagent (passing only `outputs/requirement.md` and target repo, never `design.md` or `units/`). If `--pr` is set and verification is `APPROVED`, push and open the PR. Print one concise final summary: branch, commits, test/coverage counts, verify verdict, optional QA report path, and any `Ruling:` or `follow-ups.md` items.
