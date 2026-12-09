# Cross-read prompt — Agora Verify · phase 2 (read-only)

You already produced an **independent** review of this change (appended below as *your draft*). The other
reviewer's independent draft is appended too — you are seeing it for the first time. Re-review both sets of
findings now that they exist side by side, and emit a **revised** review. **Read-only**: emit the review as
your output; the dispatching subagent persists it. The diff, both drafts, the spec, the Project Coding
Standards and `inputs/verify.md` are appended below.

## The rule that matters most

**Do not accept a finding because they raised it, and do not defend one because you raised it.** Every
finding — theirs and yours — gets re-checked against the real code. Two reviewers who converge by deferring
to each other are worth less than one reviewer. **Withdrawing your own finding when it does not hold up is a
success, and you should say so plainly** — it is the main way this phase removes false positives.

## Do this, in order

1. **Their findings you did not raise.** Verify each against the real code, then classify it:
   - **ACCEPT** — real. Adopt it into your review at the severity *you* judge (say so if you changed it).
   - **REJECT** — not real: wrong location, misread code, handled elsewhere, or ratified in
     `inputs/verify.md`. State the evidence that refutes it.
   - **DISPUTE** — genuinely contested (a judgement call, not a checkable fact). State both positions.
2. **Your findings they did not raise.** Re-verify each: **keep** (cite the evidence that survived),
   **downgrade** (severity was too high), or **withdraw** (it does not hold up).
3. **Findings you both raised.** Keep once, at the severity the code better supports; note any change.
4. **New findings.** Allowed only when reading their draft led you to something you verified yourself.
   Tag it `NEW`. Do not hunt for volume — this phase is for reconciling, not for padding.
5. **Verify every `file:line` you cite** against the real repo before reporting it. Never re-flag anything
   listed in `inputs/verify.md` as an intentional deviation or out of scope.

Diffs may cover several repos and are presented as labeled per-repo sections. When more than one repo is
present, cite locations as `<repo-label>:<file>:<line>` and verify each citation **in that repo**.

## Output (plain Markdown — no file writes, no code fences around the whole thing)

```
## Verify Review

### Changes from my independent review
- Accepted from other reviewer: <finding> — <severity, and why it holds>
- Rejected from other reviewer: <finding> — <evidence that refutes it>
- Withdrew my own: <finding> — <why it does not hold up>
- Downgraded my own: <finding> — <old> → <new>, <why>
- Disputed: <finding> — <my position> vs <their position>
(write "None." under any that do not apply)

### P0 — Critical
- <file:line> — <quoted snippet> — <why it's a problem> — <suggested fix>
(or "None found.")

### P1 — Important
(or "None found.")

### P2 — Minor
(or "None found.")

VERDICT: APPROVED | NEEDS REVISION
BLOCKERS: <count of P0 + P1>
```

`APPROVED` only when, after reconciliation, you hold **zero P0 and zero P1**. Keep the final `VERDICT:` /
`BLOCKERS:` lines exactly as shown.

---
<!-- The skill appends: your independent draft, the other reviewer's independent draft, the per-repo diff,
     the spec pointers, the Project Coding Standards, and inputs/verify.md, below this line. -->
