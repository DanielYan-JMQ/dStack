## What you checked

Before the findings, under `### Checked and correct`, list the main claims you verified and found
right, one line each with its place (`file:line`, section). It shows what your review covered.

## How to write each finding

One line per finding, most severe first, in this exact grammar (the `ledger` script reads it):

`- [{LETTER}-<n>] [P0|P1|P2|P3|question] <title> — Where: <file:line, section or id> — Why: <evidence> — Proof: L<1-5> — Fix: <exact change>`

- Number your new findings from `{NEXT_ID}` up. Never reuse an id, and never use another letter.
- **Severity scale:**
{SEVERITY}
- **Proof level**, required on every P0 and P1:
{PROOF_LEVELS}
  A P1 at L1 or L2 is tracked but does not block. Raise the level by doing the work, not by writing a
  higher number.
- Check every claim against the files you were given. Report something stated more strongly than its
  source supports.

## Findings from earlier rounds

{PACKET}

For each finding listed above under your letter, write one line:
`- [{LETTER}-<n>] RESOLVED|UNRESOLVED|UNRESOLVED-EVIDENCE|WITHDRAWN — <note>`.
A `WITHDRAWN` line and an `UNRESOLVED-EVIDENCE` line must cite evidence: a `file:line`, a stable id,
a `§` section, or a test result. Do not raise a finding again under a new id.

## The last two lines of your answer

```
VERDICT: APPROVE | REVISE
BLOCKERS: <number of your open P0, plus open P1 at L3 or higher>
```

`APPROVE` only when that number is 0. Nothing after the `BLOCKERS:` line.
