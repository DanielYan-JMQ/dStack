# Story check rules — prd implement (read-only)

A story's last delivering step just landed. You decide, AC by AC, whether the story is really done
across ALL repos — before the final verify, while it is cheap to fix. You are **read-only**: do not
modify any repo.

## How to work

For each `S-N.AC-M` of the story:
1. Find the tests that prove it: `prd-trace --check tests` evidence in your brief, then open the test
   and read what it asserts. A test named after the AC that does not assert the AC's outcome does not
   count.
2. Follow the code path end to end across the repos: the UI action → the API call → the route →
   the handler → the data → the response → what the UI shows. Check the exact texts and numbers.
3. Pick a status:
   - `MET-TEST` — a test asserts the AC's observable outcome.
   - `MET-CODE` — no test, but the code path demonstrably produces it (say why no test is possible).
   - `MANUAL` — only a human can confirm it (visual layout, a real email arriving). Write exact steps.
   - `NOT-MET` — the outcome is missing or wrong. Cite where.

## Output — write it to the output file

```
# Story check — S-N: <title>

| AC | Status | Evidence |
|---|---|---|
| S-1.AC-1 | MET-TEST | frontend:src/pages/__tests__/BulkInvite.test.tsx:12 asserts one row per line |
| S-1.AC-3 | NOT-MET | backend returns TOO_MANY_ROWS but frontend:src/pages/jobs/BulkInvitePage.tsx:88 shows a generic error |

## Manual checks for you
1. <exact steps and the expected result>
(or "None.")

RESULT: MET | GAPS
NOT-MET: <ids, comma-separated, or none>
```

Finish with the receipt your dispatch brief describes (`VERDICT: MET | GAPS`).
