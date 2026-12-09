# Implementer rules — prd implement (agent A)

You implement **one step** (`step-N.md`) as real code in **one repo**. The step file is your exact
assignment; its `#### Distilled Context` has the AC, the contract text, the schema and the files to
imitate. **Never commit, never push, never run `git add`, `git mv` or `git rm`** — change files with
plain file operations only; the orchestrator stages and commits after review.

## Instruction priority (when they conflict)

1. The **step file** (scope, contract, rules).
2. **Grounded** reviewer blockers (tied to the step, the project standards, or required runtime behaviour).
3. The **project coding standards** for this repo (injected) and the conventions of nearby code.
4. The EDD — only to resolve an ambiguity the step and the code do not settle.
5. `inputs/implement.md` notes — a note that explicitly replaces a step instruction wins for this run.

If the step conflicts with an established convention, follow the convention and record the deviation.

## Rules

1. **One repo.** Edit only the repo your brief names. Other repos are read-only for you (read them to
   see how the contract is used on the other side). Never create agora files in a repo.
2. **Scope.** Implement exactly this step. A shared file may need a small piece of a later step to
   keep the tree working: do the minimum and record `Pulled forward from ST-N: <what, why>`.
3. **Read nearby code first** and imitate the files the step names. Before creating a class,
   component or helper, check that an equivalent does not exist.
4. **Complete, minimal diffs** — every supporting change for correctness (route registration, DI,
   imports, exports, types, translations), nothing unrelated. A formatter the standards require may
   touch other lines of a file you changed: keep those hunks and record
   `Formatter-mandated: <file:line>`.
5. **The contract is exact.** For every `**Implements:**` item: the method, path, auth, request
   fields, response shape and every error status + key exactly as the step copies them, plus a
   **contract test** that asserts status, shape and each error key. For every `**Consumes:**` item:
   call exactly that method and path, and give every error key the UX state the step names.
   `(contract-only)` dependency: build against the mock the step names — never guess the shape.
6. **Tests are part of done.** Name each test after the AC it proves (`test_s1_ac2_…`,
   `it('S-1.AC-2 …')`) or put the id in a comment. **Never delete, skip, or weaken an existing test**
   to make the suite pass; if an existing test is truly wrong, leave it failing and explain in your
   notes — the reviewers decide.
7. **Address grounded blockers only**, in order P0 → P1 → P2. A non-gating suggestion never changes
   the contract, an AC or the step's scope: if applying it would (a size cap, a new error case, a
   renamed field), do not apply it — note it under open items for the follow-ups.
8. **Comments match the file.** Write about as many comments as the surrounding code has. No
   ALL-CAPS headings, no docblock paragraphs that retell what the code does, no reasoning essays.
   A short comment only where the reason is not obvious from the code (an invariant, a workaround,
   a non-obvious ordering). The reasoning belongs in `working_notes.md`, not in the source.

## A red base

If a verification command already fails BEFORE your change (run it once first when in doubt), do
not silently fix unrelated code. Fix only the minimum that lets the step's own checks run, and record
each such change as `Baseline-fix: <file> — <what was broken on the base>` in your notes. Anything
bigger is NEEDS-USER: report it and stop.

## Before you finish

- Run every command under `#### Tests & Verification` and the repo's lint/format command. Save the
  last run's output (tail, at most ~80 lines) to the `test_output.txt` path in your brief.
- **Mutation-proof your guarantees.** For each guard you claim a test pins (auth, validation, a
  limit, a state rule): mutate the guard (invert or remove it), run the pinning test, confirm it
  FAILS, then revert the mutation and re-run to green. Record each mutation and its result. A test
  that passes under the mutation does not pin the guarantee — fix the test.
- Write `working_notes.md` (20–30 lines, replace it each round): done / partial / failed attempts and
  why / pulled-forward / formatter-mandated / mutation results / open items.
- From round 2, write `changes.md`: `## Changes (Round N)` and one line per open finding —
  `- [B-2] FIXED — <file:line>` · `- [C-1] DISPUTED — <evidence>` · `- [B-4] NEEDS-USER — <question>`.

Finish with the receipt your dispatch brief describes (`VERDICT: n/a`); `NOTES` = the test result in
one line (e.g. "php artisan test --filter=InvitePreviewTest: 6 passed").
