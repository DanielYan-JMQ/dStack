# Doc module map

One page that shows how the doc module fits together: which file calls which, and which file owns
which rule. When you add, move or remove a file in the doc module, update this page.
`tests/test-doc-links.sh` fails when a file below does not exist, or when a doc module file is
missing here.

## How a doc is written

```mermaid
flowchart LR
    P[Person types /eureka:doc-compose] --> S[SKILL.md asks what is missing]
    C[An explicit call with --mode write] --> O[orchestrator.md runs one doc]
    S --> O
    O --> W[doc-write writes to the standard]
    O --> V[review-round runs one round]
    G[session-digest] --> W
    W --> D[doc-store checks and writes]
    V --> R[review-run runs the reviewers]
```

`doc-compose` and `session-digest` are bigger skills. `doc-write` is the module's small skill and
`review-round` is the review module's: they call only scripts, and bigger skills call them. A review
loop follows `modules/review/loop-rules.md`.

1. `SKILL.md` reads the request, asks one dialog for what is missing, writes a brief, and dispatches
   one subagent. An explicit call (`--mode write`) skips this and runs the orchestrator in place.
2. `orchestrator.md` prepares the doc folder, then runs `doc-write`: it reads the writing rules, the
   type's standard and skeleton, and the type's workflow, writes the draft and self-checks it.
3. `doc-store write` checks the draft for secrets and attribution, warns on the writing rules, copies
   the old text to `_versions/`, and puts the draft in place.
4. For a review, the orchestrator runs `review-round` (one round; `bin/review-run` with
   `modules/review/lenses/standard.md`), fixes through `doc-write` `mode: revise` in a loop, writes `meta.json`
   and returns the result block.

## Files

| File | Owns | Read or run by |
|---|---|---|
| `skills/doc-compose/SKILL.md` | The parameters, the brief format, the Ask dialogs, the dispatch | A person's slash call; the orchestrator, for an investigation |
| `skills/doc-compose/orchestrator.md` | The brief, the doc folder, `meta.json`, the result block | The orchestrator subagent, or an explicit caller |
| `skills/doc-compose/review.md` | The `pair` and `loop:N` reviews and review-only runs: source copies, rounds, the loop, resume | The orchestrator, only when a review was chosen |
| `skills/doc-write/SKILL.md` | Reading sources, writing to the standard, the self-check, `doc-store write` | `orchestrator.md`, `/eureka:session-digest` |
| `skills/doc-write/workflows/guide.md` | The order of work that makes a guide pass its tests | `doc-write` for a guide |
| `skills/doc-write/workflows/default.md` | The order of work for every other type | `doc-write` |
| `skills/review-round/SKILL.md` | One review round (review module): redacted copies, a prompt per reviewer, `review-run`, the ledger, a receipt | `orchestrator.md`, `/eureka:req-clarify` |
| `modules/review/lenses/standard.md` | What a reviewer reads and returns against a standard; `_findings.md` holds the finding grammar and the verdict tail | `review-round`, filled per round |
| `skills/session-digest/SKILL.md` | A bigger skill: finds a session through `record`, writes its digest through `doc-write` | A person; a handover or catch-up |
| `modules/document/standards/writing-rules.md` | The writing rules W1–W51, for every type | Every standard, the orchestrator, the reviewers, `doc-store check` |
| `modules/document/standards/guide/standard.md` | The guide format and its checklist | The writer and the reviewers of a guide |
| `modules/document/standards/guide/skeleton.md` | The empty guide | The writer of a guide |
| `modules/document/standards/system/standard.md` | The system doc format | The writer and the reviewers of a system doc |
| `modules/document/standards/system/skeleton.md` | The empty system doc | The writer of a system doc |
| `modules/document/standards/prd/standard.md` | The PRD format | `/eureka:prd-refine`, `/eureka:doc-compose` |
| `modules/document/standards/prd/skeleton.md` | The empty PRD | The writer of a PRD |
| `modules/document/standards/edd/standard.md` | The EDD format and the contract | `/eureka:prd-edd`, `/eureka:doc-compose` |
| `modules/document/standards/edd/skeleton.md` | The empty EDD | The writer of an EDD |
| `modules/document/standards/spec/standard.md` | The spec format | `/eureka:sdd-requirements`, `/eureka:doc-compose` |
| `modules/document/standards/spec/skeleton.md` | The empty spec | The writer of a spec |
| `modules/document/standards/digest/standard.md` | The session digest format and its checklist | `doc-write` for `/eureka:session-digest` |
| `modules/document/standards/digest/skeleton.md` | The empty digest | `doc-write` for a digest |
| `modules/document/standards/brief/standard.md` | The requirement brief format and its checklist | `/eureka:doc-write` (type `brief`), `/eureka:req-clarify`, the reviewers of a brief |
| `modules/document/standards/brief/skeleton.md` | The empty brief | The writer of a brief; `doc-check --type brief` |
| `modules/document/scripts/doc-store.py` | Folders, `_versions/`, `meta.json`, the safety scan, the style check, chat reading, redacted copies | `bin/doc-store` |
| `modules/review/reviewers.json` | The reviewer names and the default pair (review module) | `bin/review-run`, `doc-store config` |
| `modules/document/README.md` | What the module holds and how to add a type | People |
| `bin/doc-store` | The command on PATH | Every step above |
| `tests/test-doc-store.sh` | The `doc-store` tests | `tests/run.sh` |
| `tests/test-doc-links.sh` | The link check for this page, file paths and rule ids | `tests/run.sh` |
| `docs/doc-module-decisions.md` | Why the module is built this way | People |

## Who owns which rule

| Rule | Owner file | Cited by |
|---|---|---|
| Writing rules (language, sentences, words, dashes, diagrams) | `modules/document/standards/writing-rules.md` | All standards, `doc-write`, `modules/review/lenses/standard.md` |
| Sections and checklist of a type | `modules/document/standards/<type>/standard.md` | The workflow, the reviewers |
| Secret and attribution patterns | `modules/document/scripts/doc-store.py` | `doc-store write`, `check`, `redact` |
| Which rules a script can find | `modules/document/scripts/doc-store.py` (`STYLE_WORDS`, `STYLE_PHRASES`) | `doc-store write`, `check` |
| The verdict tail and P0–P3 | `modules/review/lenses/_findings.md` | `bin/review-run`, `bin/ledger` |

## Keeping the rules up to date

When reviewers raise the same kind of finding in two docs, do not only fix the docs. Turn it into a
rule: a line in the type's checklist, a writing rule with a new id, or a `doc-store check` pattern.
