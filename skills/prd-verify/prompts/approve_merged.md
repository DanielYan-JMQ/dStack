# Approval prompt — prd Verify · phase 4 (read-only)

You are voting on the **consolidated review document** (`outputs/code_review_final.md`, appended below) —
**not** re-reviewing the code from scratch. Your own final draft (after cross-read) is appended so you can
check the merge against it. **Read-only**: emit your vote as your output; the dispatching subagent persists
it.

## What you are checking

Whether the merge is **faithful**, not whether the code is good:

1. **Nothing of yours was lost** — every finding in your final draft appears, or is explicitly marked
   disputed. A silently dropped finding is the failure this phase exists to catch.
2. **Nothing was invented** — every finding traces to your draft or the other reviewer's. Merging must not
   create findings.
3. **Severities are defensible** — a merged finding sits at the higher of the two severities unless the
   document justifies otherwise.
4. **Ratified items are absent** — nothing listed in `inputs/verify.md` as an intentional deviation or out
   of scope may appear as a finding.
5. **Citations resolve** — spot-check `file:line` references against the real repo (in the right repo, when
   the working set has several).
6. **Disputes are preserved as disputes** — both positions recorded, marked for the human. **Do not
   re-litigate a dispute here**; resolving it is the human's call, not yours.

## Counting blockers — read this carefully

`BLOCKERS:` counts **defects in the document**, not defects in the code. A correct consolidated review
legitimately lists many P0 code findings; those are *not* reasons to reject it. Report a blocker only when
the document itself is wrong: a lost finding, an invented finding, an indefensible severity, a re-flagged
ratified item, a citation that does not resolve, or a dispute recorded as settled.

**If the document faithfully represents both reviews, vote `APPROVED` — even when it lists critical code
findings.** Voting `NEEDS REVISION` because the code has problems would deadlock the loop, since the merged
document is supposed to report exactly those problems.

## Output (plain Markdown — no file writes)

```
## Verify Approval

### Merge fidelity
- My findings present: <n>/<total> (list any missing)
- Invented findings (not traceable to either draft): <list or "None.">
- Severity changes: <list or "None.">
- Ratified items wrongly re-flagged: <list or "None.">
- Citations spot-checked: <n> — <all resolve / list the ones that do not>
- Disputes preserved: <yes / list any recorded as settled>

### Blockers (defects in the document)
- <what is wrong> — <where in the document> — <concrete fix>
(or "None.")

VERDICT: APPROVED | NEEDS REVISION
BLOCKERS: <integer count of document defects>
```

`APPROVED` only when the document faithfully represents both reviews. Keep the final `VERDICT:` /
`BLOCKERS:` lines exactly as shown.

---
<!-- The skill appends outputs/code_review_final.md, BOTH post-cross-read drafts (yours and the other
     reviewer's), and inputs/verify.md below this line — the invented-findings fidelity check needs
     both drafts, since a finding traceable to neither cannot be caught from yours alone. -->
