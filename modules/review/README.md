# review — outside judgment of a target, one round at a time

`review` asks outside models whether a target is good: a document, a code diff or a plan. It runs one
round of 1 to 3 reviewers at the same time through one lens, keeps every round on disk, and tracks
the findings from round to round, so a loop can stop on facts instead of on a reviewer's mood.

Design: `docs/review-module-design.md`. Module rules: `docs/modules-design.md` §4.0 (levels).

## Pieces

| Piece | Kind | What it does |
|---|---|---|
| `/eureka:review-round` | small skill | One round: `review-prep`, `review-run`, `ledger ingest`, a receipt. Modes `once`, `start`, `collect`. Asks nothing |
| `bin/review-prep` | script | Checks the inputs, picks reviewers and letters, makes the round folder, copies context redacted, snapshots the target, fills one prompt per reviewer, prints the `review-run` command |
| `bin/review-run` | script | Starts 1 to 3 CLI reviewers at the same time through `run-model.sh`, each in its own scratch folder; one retry; writes `status.json` |
| `bin/ledger` | script | The finding ledger: ingest a round, packets per reviewer and for the author, the gate, disputes, stagnation, proof gating |
| `lenses/` | prompts | `standard`, `focus`, `security`, `design`, `code`, `builder`, plus `_findings.md` (the finding grammar) and the proof level texts |
| `severity.md` | standard | Single canonical `P0`–`P3` + `question` rubric injected into `_findings.md` |
| `reviewers.json` | settings | Named reviewers: `preset` (read-only) and `write_preset` (for the `break` lens, not built yet); `default_pair`; `lens_defaults` |
| `loop-rules.md` | procedure | The review loop a bigger skill follows: round numbers, stop rules, the stop question, the loop in a subagent |

A bigger skill calls `review-round`. It writes the author's answers with `doc-write mode: revise`
(document module). `doc-compose`, `design-run` and `implement-run` use the module today; the sdd and
prd flow stages still run their own reviews and move to it step by step (design §15).

## Lenses

| Lens | The reviewer's question | Output | Default reviewers |
|---|---|---|---|
| `standard` | Does the target meet its standard file? | findings, `VERDICT:` + `BLOCKERS:` | the default pair (`opus`, `fable`) |
| `focus:<question>` | the caller's question | findings | the default pair |
| `security` | secrets, auth, injection, data exposure, unsafe defaults | findings | `codex` |
| `design` | codebase grounding, unit interfaces, parallel safety, coverage (delta-only in round 2+) | findings | `codex` |
| `code` | a code diff against its design and unit contract: contract compliance, correctness and safety, test strength, reuse and lean code (delta-only in round 2+) | findings | the default pair |
| `builder` | Could you build this without asking the author? | questions, `GAPS: <n>` | `sonnet` |
| `break` | Break this and prove it with a run | not built yet (design §6.7) | |

## The module contract

| Field | For `review` |
|---|---|
| **Abilities** | one review round of a target through a lens (`review-round`); the loop procedure (`loop-rules.md`) |
| **Inputs** | `target` (`doc:`, `diff:`, `plan:`), `lens`, `reviewers`, `stage_dir`, `round`, `standard`, `purpose`, `context`, `already_checked`, `decisions`, `repos` |
| **Outputs** | per round `<stage_dir>/round-NN/`: `brief_<l>.md`, `review_<l>_raw.md`, `review_<l>.md`, `status.json`, `target/`, `read/` (standard copies, `delta.diff`, a copy of `changes.md`), `ctx/`; `<stage_dir>/ledger.json`, `letters.json`; for `builder`, `<stage_dir>/gaps-<n>.md`; the receipt (`REVIEW:` … `GATE:` … `RESULT:`) |
| **Records** | none yet. The rounds stay in the stage dir; a doc's `meta.json` `reviews` points at them |
| **Settings** | `EUREKA_REVIEWERS_DEFAULT=a,b` (the default pair: the environment, then the project's `.env`, then the eureka-stack `.env`, then `default_pair`; `review-prep --show-defaults` shows which applies); `reviewers.json` (`EUREKA_REVIEWERS` replaces its path; the old `EUREKA_DOC_REVIEWERS` still works for `doc-store config`); `max_rounds` (default 5) |
| **Mechanical checks** | `review-run` statuses (a tail is required; an approval listing a gating finding is invalid; a `GAPS:` count must match); `ledger` (finding grammar, proof levels, evidence on disputes); `brief` (no unfilled slot) |
| **Stops** | `GATE: pass`; `max_rounds`; an `ESCALATE` dispute; `STAGNATION`; a reviewer `limited` (no retry; the receipt gives the time) |
| **Tests** | `tests/test-review.sh` (`review-prep` and `review-run`, offline, fake reviewers), `tests/test-ledger.sh` (P3, reviewer D), `tests/test-plugin-structure.sh` (the skill, its level, no removed skill named) |

## Rules every part keeps

- **Reviewers only read.** They run on read-only presets, each in its own scratch folder, and see only
  the round's `target/`, `read/`, `ctx/` and the repos. A reviewer never reads another reviewer's review of the
  same round.
- **Redacted copies only.** Sources go to reviewers through `doc-store redact`; never a raw transcript.
- **No pass without proof of a review.** A reviewer that is not `ok`, an empty output or a missing
  tail never counts as a pass. The gate comes from the ledger's counts, never from a VERDICT word.
- **One severity scale:** `P0` to `P3` plus `question`. `ledger` still reads the old `blocker` and
  `suggestion`, so old rounds replay.
