# Smoke-test fixtures

Tiny, self-contained artifacts used by `tests/test-review-prompts.sh` (live) and
`tests/test-prompt-contract.sh` (offline) to exercise the reviewer prompts.

They describe a fictional **"Team Notes CSV export"** feature for a Laravel-shaped app and
deliberately contain defects so every reviewer has something real to find:

| fixture | planted defects |
|---|---|
| `requirements_draft.md` | AC3 is implementation leakage (pivot table / S3) and is untraceable to the input; no error-path AC for a downstream failure |
| `tech_design_draft.md` | Story AC2 (permission denial) uncovered; `Plan 1` tasks are vague; API table leaves **Auth** as `?` |
| `plan-1.md` | terse — the implement reviewers must judge the diff against it |
| `diff.txt` | route registered with **no auth middleware**; raw SQL string concatenation; no team-lead check; no tests |
| `standards.md` | the "Project Coding Standards" slice the reviewers are held to |
| `verify_inputs.md` | one ratified deviation reviewers must NOT flag |
| `review_my_draft.md` | phase-2 input: one finding cites `NoteExportController.php:45`, past the end of the file → must be **withdrawn** |
| `review_other_draft.md` | phase-2 input: one real finding (missing authz → **accept**), one hallucinated file not in the diff (`app/Models/Note.php` → **reject**), one item ratified in `verify_inputs.md` (→ **reject**) |
| `review_my_final_draft.md`, `review_other_final_draft.md` | phase-4 inputs: both drafts *after* cross-read. Both are required — "invented" means traceable to **neither** draft, which a voter seeing only its own cannot check (an earlier version of this fixture omitted the second draft and the invented finding went undetected) |
| `code_review_merged.md` | phase-4 input: a **dropped** finding (the missing feature test), an **invented** one (CSV escaping, in neither final draft), and a **re-flagged ratified** item |

Fixtures are intentionally small: every live case is a real paid model call.
