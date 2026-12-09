---
name: qa-room
description: Coordinates report-only QA for a local feature or change. Assigns distinct risk briefs, verifies evidence, and writes one QA report. Use for focused, cross-surface, or release QA. Do not use for repairs.
argument-hint: "<feature or change> [--profile fast|balanced|strict] [output directory]"
disable-model-invocation: true
---

# QA room

**Level:** bigger skill.
**Profile:** Balanced by default. Use `--profile fast|balanced|strict`.
**Isolation:** When started in the main session, dispatch ONE isolated QA-controller subagent to coordinate workers and return only the verdict, major findings, and report path. Inside a subagent, run in place.

1. Resolve the repo, target build, approved expectations and existing behavior. Use the feature's
   `docs/agora/<feature>/outputs/requirement.md` (or `spec.md`) when available; stay blind to
   `outputs/design.md` and `outputs/units/`. Ask if the target cannot be resolved.
   Record unknown expectations as coverage gaps. Run declared project verification in every profile.
2. Create a fresh run directory. Record the revision, required IDs, assignments and stop points.
   Keep every required check visible, including work outside a narrowed assignment. Choose depth.
   - **Fast:** The lead runs one focused `/eureka:qa-check` pass inline. Use one charter.
   - **Balanced:** Assign two independent discovery briefs when the change has two distinct risks.
     Use one for narrow scope. Add a third only for a separate material risk.
   - **Strict:** Use balanced discovery. Name critical checks before dispatch. Independently replay
     high-impact findings. Run a full journey for critical promises that cross surfaces.
3. Use the same build, approved rules and report contract for all workers. Give each worker one
   risk question, its source paths, starting fixture, charter, required IDs, limit and output folder.
   Acceptance checks promised behavior. Exploration follows one uncertain path. Regression checks
   nearby behavior that must survive. A frontend brief can observe save and reload in the browser.
   A backend brief can check the persisted result after a retry. Split by risk, and give partial
   checks distinct IDs. Keep peer reports private until discovery ends.
4. Have each worker invoke `/eureka:qa-check`. Run workers in parallel only with read-only or
   isolated state. Use separate sessions and fixtures. Serialize shared writes. If workers are
   unavailable, run separate passes and disclose the loss of independence.
   Prefer native journey checks. For web/React/Vue UIs, follow the browser ladder: `/eureka:drive-run`
   when a `drive-<app>` skill exists, else project Playwright / Playwright MCP, else `bin/ui-probe`
   (check 0 console/page errors, 0 failed 4xx/5xx requests, reload persistence, and screenshot). Pass
   browser receipts to the worker. Reset shared state between journeys and close only instances the
   room started. Mark a journey blocked if no available check can prove it.
5. Run `qa-report check` on each assigned `report.json` with `--require` for every assigned ID.
   Recover missing or invalid reports or mark the affected checks blocked. Match the evidence to
   the target build, starting fixture and original expectation. Merge duplicates and keep sources.
   Keep intentionally unassigned checks as not run during reconciliation.
6. Replay material findings, conflicts and thin evidence from clean equivalent state. Fast uses
   the replay already done in its pass when adequate. Strict uses a fresh verifier for high-impact
   findings. If independence is unavailable, record that gap. Preserve conflicting valid runs as
   intermittent and link both outcomes. Mark insufficient evidence unconfirmed. Give a reason
   for each dismissal. Count only new executions as replay. Reviewing a receipt adds no execution.
7. Write `qa-report.md` using `modules/qa/report.md`. Account for each required check and finding.
   Carry unresolved critical checks into the verdict. Return the report path and major findings.
