# document — the doc module

The doc module's shared files. Skills read them; nothing here runs on its own. It is one of the
feature modules under `modules/`; each module keeps its own data and scripts in its own folder.

## Standards

`standards/<type>/` holds one folder per document type. Every skill that writes or reviews that type
reads the same files, so a format is defined in one place only.

| File | Purpose | Read by |
|---|---|---|
| `standard.md` | When to use the type, the sections in order, the rules for each section, and the ready checklist | Author and reviewers |
| `skeleton.md` | The empty document: headings in order, one hint line under each | Author, to start a new doc |
| `excerpt.md` | Optional. 15–30 lines of a real doc that passed review, to show tone and density. It shows shape, not facts | Reviewers |

`standards/writing-rules.md` holds the writing rules for every type, with stable ids (W1–W51). A
standard cites it instead of repeating it, and reviewers cite a broken rule by its id. A removed rule
leaves a gap; never renumber. `docs/doc-module-map.md` shows which file calls which and which file
owns which rule; `tests/test-doc-links.sh` checks both stay true.

| Type | Standard | Used by |
|---|---|---|
| `spec` | `standards/spec/standard.md` | `/eureka:sdd-requirements` |
| `brief` | `standards/brief/standard.md` | `/eureka:req-clarify` (through `/eureka:doc-write`) |
| `prd` | `standards/prd/standard.md` | `/eureka:prd-refine` |
| `edd` | `standards/edd/standard.md` | `/eureka:prd-edd` |
| `system` | `standards/system/standard.md` | `/eureka:doc-compose` |
| `guide` | `standards/guide/standard.md` | `/eureka:doc-compose` (with `skills/doc-write/workflows/guide.md`) |
| `digest` | `standards/digest/standard.md` | `/eureka:session-digest` |

A skill finds a standard from its own directory as `../../modules/document/standards/<type>/standard.md`.

## Add a type

1. Create `standards/<type>/` with `standard.md` and `skeleton.md`.
2. Add a row to the table above.
3. Point the skill that writes the type at the new standard.
4. If the type needs its own order of work, add `skills/doc-write/workflows/<type>.md`.
5. Add the new files to `docs/doc-module-map.md`.

## Small skills

The module's own skills. Each one calls only scripts, and bigger skills call them.

| Skill | Does | Called by |
|---|---|---|
| `skills/doc-write/SKILL.md` | writes one doc of a type to its standard and the writing rules, then `doc-store write` (a doc folder, or `--file` for a file the caller owns). `mode: revise` is a review loop's author pass: it answers the open findings in `changes.md` | `/eureka:doc-compose`, `/eureka:session-digest` |

Reviews belong to the review module (`modules/review/README.md`): `/eureka:review-round` runs one
round against a type's `standard.md`, and `modules/review/loop-rules.md` is the loop.
`/eureka:doc-compose` is a bigger skill built from these: the dialog, the similar-doc check, the
review loop and `meta.json`.

## Scripts

`scripts/doc-store.py` (on PATH as `doc-store`) does the file side of `/eureka:doc-compose`: the
config, the similar-doc search, the doc folder with `_versions/`, `meta.json`, and reading chat
transcripts for locators. Its tests are `tests/test-doc-store.sh`.

## Reviewers

The named reviewers live in the review module: `modules/review/reviewers.json`. Each name maps to a
`run-model.sh` preset in `presets.json` (`codex`, `fable`, `sonnet`, `opus`), and the default pair
(`opus`, `fable`; `EUREKA_REVIEWERS_DEFAULT` in a project's or the eureka-stack `.env` replaces it) is
used when none is named. `doc-store config` lists them.
