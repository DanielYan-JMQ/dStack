# QA sources

Read ISTQB and Session-Based Test Management first when revisiting the QA workflow.
Then use the agent references to compare how each tool assigns work and verifies findings.

## Human QA methods and studies

- **ISTQB Foundation Level syllabus, §§4.2, 4.4 and 5.2.** Match the technique to the risk.
  Use boundary analysis for limits, decision tables for combinations of rules, and
  state-transition checks for workflows that depend on prior actions.
  [ISTQB syllabus v4.0.1](https://istqb.org/wp-content/uploads/2024/11/ISTQB_CTFL_Syllabus_v4.0.1.pdf)
- **Session-Based Test Management.** Give each tester a focused, timeboxed charter. Use a shared
  report format and debrief. This is the closest human analogue to a `qa-check` assignment and
  the `qa-room` handoff. [Bach's original article](https://www.ida.liu.se/~TDDD04/labs/2020/exploratory_testing/stqe-sbtm.pdf)
- **Leveau et al. on exploratory coverage.** Directing testers toward less-explored interactions
  led to wider, deeper and less repetitive sessions. The study measured exploration coverage.
  This motivates distinct discovery briefs. [Controlled studies](https://onlinelibrary.wiley.com/doi/full/10.1002/stvr.1827)
- **Itkonen and Mäntylä on scripted and exploratory QA.** The replicated experiment found similar
  defect detection on its chosen application. Exploratory testing took less design effort and
  produced fewer false positives in that experiment. [Replicated comparison](https://mmantyla.github.io/ESEJ_ET%20Replication_Itkonen_2013.pdf)

## Agent QA skills and tools

- **GStack `qa-only`.** Scale depth with the scope. Its exploratory workflow runs a baseline,
  picks the next probe from what it observed, and limits the session.
  [Report-only QA skill](https://github.com/garrytan/gstack/blob/main/qa-only/SKILL.md) · [Exploratory workflow](https://github.com/garrytan/gstack/blob/main/qa/sections/exploratory.md)
- **`enhance-qa`.** Give discovery and failure reproduction to different agents. A lead sets the
  scope and budget, then consolidates verified results. [Workflow and roles](https://github.com/rohanvijaykumar/enhance-qa#how-it-works)
- **Opslane Verify.** Ask which broken behavior could still pass a proposed check. For example,
  pair an expected rejection with an allowed input to catch a handler that rejects every request.
  [Verification workflow](https://github.com/opslane/verify)
- **Anthropic `webapp-testing` and Playwright Test Agents.** Anthropic's skill shows how to run
  browser checks against a local app and capture evidence. Playwright separates planning, test
  generation and repair into distinct roles. [Web app testing skill](https://github.com/anthropics/skills/blob/main/skills/webapp-testing/SKILL.md) · [Playwright Test Agents](https://playwright.dev/docs/test-agents)
- **Browserbase `ui-test`.** Choose between change-based, exploratory and parallel browser passes.
  Use separate sessions when parallel checks need isolated browser state.
  [UI testing skill](https://github.com/browserbase/skills/blob/main/skills/ui-test/README.md)
- **Superpowers `verification-before-completion`.** Run the relevant command and inspect its
  current output and exit status before reporting a pass.
  [Verification skill](https://github.com/obra/superpowers/blob/main/skills/verification-before-completion/SKILL.md)

The human studies and agent examples motivated distinct briefs and a common evidence standard.
Use the [local comparisons](README.md#profile-comparison) to judge how those choices performed in Eureka.
