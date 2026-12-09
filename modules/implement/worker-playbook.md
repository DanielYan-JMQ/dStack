# Implementer Worker Playbook

Follow this contract when building one implementation unit (`unit-NN.md` or `task-N.md`).

## 1. Ground, Reuse, and Scope
- Read the unit spec whole, then scan nearby repo helpers, utilities, and conventions before writing code.
- **Reuse ladder** (take the first option that fully works):
  1. Skip features, options, and abstractions nobody asked for.
  2. Reuse an existing helper, service, or pattern already in this codebase.
  3. Use the standard library or platform feature unless the repo has a house helper.
  4. Use an already-installed dependency; never add a new dependency for a few lines.
  5. Write one readable line, or the minimum new code that works cleanly.
- **Be lazy about the solution, never about the change.** Finish every caller, test, fixture, and export your change touches. Keep validation and error handling when moving or merging code.
- **Never cut:** trust-boundary validation, house safety patterns (atomic writes, transactions), error handling across the full entry-point boundary (including loading inputs), security, accessibility, or anything in the spec.
- Edit ONLY declared `Files:`. Never touch sibling units, run `git add`/`commit`, or spawn subagents.

## 2. Vertical-Slice TDD and Test Strength
- Work one behavior at a time. Write one failing behavioral test, watch it fail for the right reason, write minimal code, and verify green.
- Cover every new branch and error path you add. Never use coverage-ignore pragmas (`# pragma: no cover`, `istanbul ignore`, `v8 ignore`, `@codeCoverageIgnore`) to hide gaps.
- Skip test-first only when no cheap local test seam exists; run the closest executable check instead.
- **Two-mutation check (critical guards):** on `strict` (or critical trust boundaries), confirm breaking the guard fails the test and refactoring internals keeps it green.
- Never weaken, skip, or delete an existing passing test to make the suite green.

## 3. Deviation Rules and Anti-Thrash
- **Auto-fix (inside declared files):** fix minor local bugs, missing imports, or local fixture issues and log them in `working_notes.md`.
- **Reversible small choices:** pick the cleanest option matching repo conventions and note it in your receipt for a `Ruling:`.
- **STOP and return `BLOCKED` or `NEEDS_CONTEXT`** when code contradicts the contract, edits exceed `Files:` (`scope_expansion`), or baseline tests are red. Also stop after two failed fixes on the same failure (`attack-the-premise`).

## 4. Pre-Handoff Deslop and Comment Hygiene
Before finishing, inspect your own diff and remove:
- Long AI-style comments, docblock essays that retell code, ALL-CAPS banners, and narrating comments.
- Keep comments rare, brief, and human-readable: one short line explaining only the non-obvious *why*.
- Mark any intentional shortcut with a known limit as `shortcut: <limit>, <when to upgrade>`.
- Delete speculative guards, unused wrappers, dead shims, debug prints, and internal plan IDs (`unit-03`, `Wave 2`) in production source.

## 5. Return Receipt (<= 15 lines)
Write verbose notes to `history/implement/<unit>/working_notes.md` and reply with only:

```text
UNIT: <unit-id>
STATUS: DONE | DONE_WITH_CONCERNS | BLOCKED | NEEDS_CONTEXT
FILES: <comma-separated changed paths>
VERIFY: <exact command> -> PASS | FAIL (<summary>)
MUTATIONS: <guards verified, or n/a>
RULINGS: <reversible choices made, or none>
NOT_CHECKED: <what was skipped/unverified and any risk, or none>
NOTES: <one line — blockers, concerns, or none>
```
