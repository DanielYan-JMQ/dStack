# QA report contract

A charter sets a scope, style, stop point and required check IDs. Give each named acceptance
criterion a stable ID. If the source only numbers requirements, use an ID such as `FR-2/AC-1`
and keep its source location in the expectation.

## Assignment report

Save UTF-8 JSON named `report.json` at the root of the assignment's private output directory.
Use one check entry per observation summary. A failed entry is a finding for the lead to assess.

```json
{
  "target": "checkout at 5fae91c with local changes",
  "charter": "Acceptance for saving preferences",
  "checks": [
    {
      "id": "AC-2",
      "status": "fail",
      "expected": "AC-2: the selected setting survives a reload",
      "action": "Fixture: new user. Select Weekly, save, reload Preferences.",
      "observed": "The save toast appeared. Reload restored Daily. Same result on clean replay.",
      "evidence": ["first/trace.zip", "replay/trace.zip"]
    }
  ]
}
```

- `pass` and `fail` require an expectation, action, observation and at least one nonempty
  evidence file. Artifact paths are relative to the report directory. Put tool logs and existing
  journey receipts there when needed, with sensitive values removed.
- Use `blocked` when a prerequisite or adequate evidence is missing. Use `not_run` when
  the charter skipped the check or ended before it could be attempted. Give the reason in
  `observed` and include any partial evidence.
- An intermittent observation preserves every known outcome and artifact. A pass on retry does
  not erase an earlier observed violation. If no expectation is established, report the question
  instead of assigning a failure.
- A run based on existing evidence names the original command, fixture and run. Another worker's
  claim by itself supplies no new observation.

`qa-report check <report> [--require <id>]...` checks structure, required IDs and local
evidence paths. It exits nonzero for an unusable report. The reader judges what the evidence proves.

## Room report

Record scope, revision or build, environment, and each charter's raw report path. List each
required check with its verdict and evidence or reason. For each distinct finding, give an ID,
impact, source of the expectation, fixture and replay steps, actual result, artifact links
and the lead's disposition with its basis. Dispositions are confirmed, intermittent,
unconfirmed and dismissed. State demonstrated defects and required coverage separately. Include
intermittent violations, skipped checks and infrastructure blockers. The scope is clean only
when every required check passes, with zero demonstrated defects and zero unresolved findings.
