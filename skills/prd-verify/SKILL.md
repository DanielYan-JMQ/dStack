---
name: prd-verify
description: Use to run the prd-suite final verification after every step is implemented — a 2-agent deliberation (Claude + one configurable reviewer) over the whole feature across all repos, with a mechanical cross-repo contract check (EDD API-N vs real routes and call sites) and AC-to-test traceability first, independent reviews, evidence-typed cross-read of disputed items only, a merged outputs/code_review_final.md, and an approval vote. Invoked as /eureka:prd-verify. Triggers on "agora prd verify", "final review of the feature", "verify across backend and frontend".
---

# prd-verify — the final review across repos

Each step was reviewed inside ONE repo. This stage reviews the **whole feature** across all repos,
with a special eye on the **seams**: does the React code call what the Laravel code serves, and does
every story AC hold end to end? **Agent A** (Claude) and **reviewer B** (a configurable model) review
independently, cross-read only where they disagree, and A merges the result into
`outputs/code_review_final.md`. Mechanical checks run first.

## Preconditions

- **Resolve the config** — never read `agora.json` directly:
  ```
  resolve-config --feature-dir docs/agora/<feature> --stage verify --validate --explain --dispatch
  ```
  `--validate` exit 4 → stop. `verify_cycles` (task-only) is 0 on the first pass.
- **Suite check:** `suite` must be `prd`. **Stage check:** `stage` must be `verify` (set by
  `/eureka:prd-implement` when `prd-state next` reports every step done). If `stage` is `implement`,
  finish the steps first — do not verify a half-built feature.
- Known state to inject into both reviewers: `outputs/implementation_log.md`,
  `outputs/follow_ups.md` (if present), `outputs/story_checks/`, and `inputs/verify.md` (focus areas,
  intentional deviations, out-of-scope — never re-flag those).

## Project context (injected)

`build-context --rules-dir <project_rules_dir> --standards` plus `--repo <label>` for every repo.

## The diff under review

Per repo, the feature diff against the MERGE BASE:
`plan-diff --repo <path> --base <base_ref> --merge-base --label <label>` — three-dot semantics, so
commits the base branch gained after the feature branch was cut never show as reversed changes (with
`commit_mode: off` it also shows the uncommitted work and the new files). Save each as
`history/verify/cycle-C/diff_<label>.md` (C = `verify_cycles`) and pass the PATHS to the reviewers.
Every verify pass writes under its own `history/verify/cycle-C/`, so a remediation cycle never
overwrites the record of the previous one.

## Roles — lean orchestrator + dispatched Claude subagents

- **Orchestrator = the in-session Claude**, kept **lean**: it runs the mechanical checks, builds
  briefs with `brief` from `briefs/dispatch.md` + `briefs/review.md` (one template for all
  phases — unused slots are `none`), **dispatches Claude subagents** for agent A and reviewer B through the phases, reads
  **receipts**, enforces the early exit and the approval cap, and advances `agora.json.stage`. It
  holds **paths + summaries**.
- Agent A reviews, then merges. Reviewer B runs in the mode `--dispatch` reports.
- Briefs, dispatch modes and receipts follow the file bus of the other prd stages (built by `brief`,
  static parts first, `native:*` vs `cli`, a 10-line receipt, paths not content). Verify has no
  ledger: its phases are independent → cross-read → merge → approve.

<!-- shared:dispatch-fallback -->
### If subagent dispatch is unavailable (fallback — NOT an equivalent)

If the Agent tool is unavailable, or the user has a standing rule against subagents, the orchestrator MAY
call `run-model.sh` directly. This is a **degraded fallback**, and taking it means the orchestrator must
also take on everything the worker subagent would have done:

- **clean + verify the raw output itself** — strip CLI preamble, and check every cited `file:line` against
  the real repo. This is the step that catches hallucinated locations; skipping it is how invented findings
  reach the artifact.
- **write the artifact** (`outputs/artifacts/<stage>/...`) and the round's `history/` snapshot.
- accept that **full drafts and reviews now occupy orchestrator context** — precisely what the worker split
  exists to prevent. Expect degradation over a long loop.

**Say so explicitly when you take this path, and do not call it equivalent to dispatching — it is not.**
**Do not ask the user to re-authorise dispatch.** Invoking this skill *is* the request for the
architecture it documents, so a standing "no subagents unless asked" preference is already satisfied —
dispatch, and simply note that you are doing so. Take this fallback only when the Agent tool is genuinely
**unavailable** (a missing capability), never as a way to honour a general preference.

## Phase 0 — mechanical checks (before any model)

1. **Contract:** in each backend repo, `php artisan route:list --json > history/verify/cycle-C/routes_<label>.json`
   (Laravel; for another framework, produce the same JSON shape or skip with a note; if `route:list`
   cannot boot the app, say so and run the check with `--consumer` only). Then
   `contract-check --edd outputs/edd.md --routes <label>=history/verify/cycle-C/routes_<label>.json …
   --consumer <label>=<path> …` for every repo → `history/verify/cycle-C/contract_check.md`.
2. **AC ↔ tests:** `prd-trace --feature-dir docs/agora/<feature> --check tests --repo <label>=<path> …`
   → `history/verify/cycle-C/trace_tests.md`.
3. Both outputs go into both reviewers' briefs. Every error line is a P1 candidate the reviewers must
   confirm or refute with evidence (a contract error the tool reports is rarely wrong, but a
   concatenated URL can hide a real call site).

## The deliberation

```
PHASE 1 — INDEPENDENT  A and B review BLIND (prompts/independent.md; cycle ≥ 1: prompts/reverify.md)
                       → history/verify/cycle-C/phase1/review_a_draft.md, review_b_draft.md
                       EARLY EXIT: both approve with zero P0/P1 → write a clean code_review_final.md;
                       copy every `Proof: L1`/`L2` P1 lead from either draft under its `## Needs proof`
PHASE 2 — CROSS-READ   each reads the other's draft (prompts/cross_read.md). Only findings ONE of them
                       raised are re-checked, each with AGREE / DISAGREE-EVIDENCE (must cite code) /
                       DISAGREE-CONCERN (becomes a dispute, never a removal). No open debate.
                       → history/verify/cycle-C/phase2/review_a_draft.md, review_b_draft.md
PHASE 3 — MERGE        A consolidates → outputs/code_review_final.md (prompts/merge.md), grouped by
                       severity and repo; disputes marked for the human
PHASE 4 — APPROVAL     both vote on the MERGED DOCUMENT's fidelity (prompts/approve_merged.md), with
                       both phase-2 drafts appended; A revises on rejection; at most 3 rounds
                       → history/verify/cycle-C/phase4/round-NN/
```

Throughout: every cited `repo:file:line` is verified in that repo before it is trusted.

## Brief slots

One template, `briefs/review.md`, for every phase; `none` for the slots a phase does not use. Save as `history/verify/cycle-C/phase-P/brief_<a|b>.md`.

| Slot | Value |
|---|---|
| `{ROLE}` · `{PHASE}` · `{CYCLE}` | `A` or `B` · `1` / `2` / `4` (or `1-reverify`) · `verify_cycles` |
| `{FEATURE_DIR}` · `{REPOS}` | the feature dir · `<label> at <path>` for every repo |
| `{DIFF_PATHS}` | `history/verify/cycle-C/diff_<label>.md` per repo (cycle ≥ 1: the fix-scoped diffs) |
| `{SPEC_PATHS}` | `outputs/prd_final.md`, `outputs/stories/`, `outputs/edd.md`, `outputs/plan/` |
| `{KNOWN_STATE_PATHS}` | `outputs/implementation_log.md`, `outputs/follow_ups.md`, `outputs/story_checks/` (only those that exist) |
| `{MECHANICAL_PATHS}` | `history/verify/cycle-C/contract_check.md`, `history/verify/cycle-C/trace_tests.md` |
| `{VERIFY_NOTES}` | `inputs/verify.md` |
| `{OWN_DRAFT}` · `{OTHER_DRAFT}` | phases 2 and 4: the reviewer's own and the other reviewer's previous draft; phase 1: `none` |
| `{MERGED}` · `{OUTPUT_PATH}` | phase 4: `outputs/code_review_final.md`, else `none` · the file this phase writes |

`briefs/dispatch.md` slots: `ROLE` (`agent A` / `reviewer B`) · `ROUND` = the phase (`1`, `2`, `4`, or
`4-rNN` for an approval round) · `FEATURE_DIR` · `MODEL` = the resolved preset · `MODE` = its
`--dispatch` value · `BRIEF_PATH` = the saved brief · `REPOS` · `WRITE_PATHS` = the one output file ·
`TIMEOUT` = 1800 · `RAW_PATH` = `<output>_raw.md` or `n/a (native)` · `ANCHOR` = `## Verify Review`
(phases 1–2) or `## Verify Approval` (phase 4).

## Scoped re-verify — remediation cycles (`verify_cycles` ≥ 1)

After `/eureka:prd-verify-fix` ran fixes, phase 1 uses `prompts/reverify.md` instead: inputs are the
previous `code_review_final.md`, the findings listed under the newest
`## Accepted for fixing — cycle N` section of `inputs/verify.md`, the `step-fix-N.md` files, and the
fix-scoped diffs — `plan-diff --since history/implement/ST-fix-N/marker_<label>.json` for fix steps,
`plan-diff --since history/verify-fix/micro-marker_<label>.json` for micro fixes. Each reviewer verdicts every
named finding CLOSED / NOT CLOSED with evidence and reviews only the fix diffs for new breakage.
Phases 2–4 run unchanged. Findings the remediation did not name carry over at their recorded state.

## Exit — where the findings go

On convergence take exactly one exit and say which:

1. **Clean — `stage = done`.** Zero P0 and zero P1 in `code_review_final.md`. If P2s remain, recommend
   `/eureka:prd-verify-fix` to disposition them.
2. **Open P0/P1 — hand to `/eureka:prd-verify-fix` (mandatory).** No remediation plan here: the user
   adjudicates first. prd-verify-fix composes the fix steps from accepted findings, increments
   `verify_cycles`, and holds the **cycle cap**: after 2 remediation cycles (`verify_cycles >= 2`)
   another loop is not the answer — report what is open instead.
3. **Disputes, or fixes that change required behaviour** — also `/eureka:prd-verify-fix`; behaviour
   changes go through `amend --class scope-change` there.

Never set `done` with open P0/P1, and never rewrite findings away to reach it.

### Next step

Print the exact next command (with the real feature name):
- any finding at all, a non-empty `## Needs proof` included → `/eureka:prd-verify-fix <feature>`;
- fully clean → the feature is done. Remind the user to push each repo's feature branch and open the
  pull requests (the flow never pushes), and — if stories are in Jira — that their status is theirs to
  move.

<!-- shared:amend-path-prd -->
## Amending an approved upstream artifact

A later stage regularly **disproves** something an earlier, already-approved artifact asserted: a
scout shows a PRD premise is false, the EDD needs a behaviour the stories never stated, a step finds
the contract cannot work. This is the normal case, not an exception. Do **not** hand-edit the
approved artifact (that destroys the record of what was approved) and do **not** proceed on an
artifact you know is wrong.

Use **`amend`** (on PATH from the plugin's `bin/`). It appends to the artifact's `## Amendments`
section and marks the superseded text in place, leaving the approved body intact. `--artifact` takes
whichever approved artifact is wrong — `outputs/prd_final.md`, `outputs/stories/S-N.md`,
`outputs/edd.md`, or `outputs/plan/step-N.md`:

```
amend --artifact outputs/edd.md --title "<what is wrong>" \
      --class correction|scope-change --raised-by "<this stage/step>" \
      --supersedes "<verbatim text being replaced>" --change "<what is true instead>" \
      --evidence "<repo:file:line>" --impact "<downstream artifacts now stale>"
```

- **`correction`** — the artifact stated something factually wrong about the code. Requires
  `--evidence`. Apply it and tell the user.
- **`scope-change`** — required *behaviour* changes (an AC, a new requirement, a scope boundary).
  That is the product owner's decision: `amend` **refuses** it without `--approved-by`. Ask the user,
  then record their sign-off.

**Machine-read lines must change too.** The tools read the body, not the `## Amendments` section:
when an amendment changes a heading or field that a tool parses (`### PRD-N:`, `**Covers:**`,
`#### API-N: METHOD /path`, `**Owner:**`, `**Depends on:**`, `**Delivers:**`), also edit that line
in place to the new value — the amendment entry keeps the old text as the record. Then re-run the
gates the artifact feeds (`prd-trace`, `plan-graph --strict`, `contract-check --edd`).

Then **propagate**: state what you did about every artifact in `--impact`. Published copies are now
stale too — `publish-sync --feature-dir <f> plan --target prd|stories|edd` will show them as
`update`; tell the user to run `/eureka:prd-publish` for each target that changed.

## Reviewer-output hygiene

| Phase | Prompt | Slice from | Tail |
|---|---|---|---|
| 1 | `prompts/independent.md` / `prompts/reverify.md` | `## Verify Review` | `VERDICT:` / `BLOCKERS:` (P0 + P1 at L3+) |
| 2 | `prompts/cross_read.md` | `## Verify Review` | `VERDICT:` / `BLOCKERS:` (P0 + P1 at L3+) |
| 4 | `prompts/approve_merged.md` | `## Verify Approval` | `VERDICT:` / `BLOCKERS:` (document defects) |

Missing anchors → re-run once; still malformed → NEEDS REVISION, never an approval. Phase-4 blockers
count defects in the DOCUMENT, not in the code — a faithful review that lists P0s is approved.

<!-- shared:reviewer-stats -->
### Check the reviewers are actually reviewing

At convergence (and at the end of the stage), run:

```
reviewer-stats --feature-dir docs/agora/<feature>
```

It reads the reviews already on disk — no extra model calls — and flags a reviewer that raised **zero
blockers** while **approving artifacts the other reviewer blocked**. That reviewer is not adding
information, and "both approved" then means one reviewer approved. Surface the warning to the user and
recommend a stronger model for that role; do **not** treat a rubber-stamp approval as convergence
evidence. An empty or unparseable review is never an approval.

<!-- shared:backgrounding -->
### Long model calls must not run in a capped foreground

A big review can take many minutes, and a
harness that caps foreground commands (Claude Code caps Bash at 10 minutes) will kill it mid-flight,
leaving a truncated or 0-byte artifact. Dispatch long calls in the background and poll, and give
`run-model.sh --timeout` a value below the point you would give up. `run-model.sh` enforces that
timeout itself (killing the whole process tree) and exits **124** on a kill and **6** on empty output —
neither is a verdict. Never record a killed or empty call as an approval; re-run it.

<!-- shared:completion-evidence -->
## Evidence before claims

Adapted from `superpowers:verification-before-completion` and `superpowers:executing-plans`:

```
If you have not run the verification command in this message, you cannot claim it passes.
```

A diff that looks right is not evidence. Neither is a test that was run two steps ago, on different
code, nor a suite someone else reported green.

Before reporting a task, a step or a stage complete, all of these must hold **with output you read
in this session**:

- the test command the brief names was actually run here, and you read what it printed
- that run passed. **A failing run records nothing** — the work is in progress, not complete
- every expectation the brief states was compared against real output, not assumed from the change
- every deviation from the brief is recorded with its reason

If any line is missing, name which one and report the work as **in progress**. Rounding a partial
result up to complete is worse than stopping, because nobody returns to check a thing already marked
done.

<!-- shared:converging-rounds -->
## Making rounds converge instead of repeat

A review loop goes endless for one reason: **every round is allowed to be a first round.** The
reviewer looks at the whole artifact again, finds things it did not mention before, and the author
answers by adding text — so the artifact grows, the new text gives the next round more to find, and
the blocker count never falls. A real run went 6 → 6 → 4 blockers across three rounds while the
draft grew from 264 to 345 lines, and stopped only when a human killed it.

Three rules end that. They cost nothing and they apply to every stage with a reviewer.

**1. Round 1 is the only round that may find new things.**
Tell the reviewer its round number. Round 1: find everything, this is your one pass over the whole
artifact. **Round 2 and after: check only whether your OWN prior findings were addressed.** Anything
new you notice is written under `### Late observations` and goes to follow-ups — it is not a blocker
and it does not gate this stage. A finding that genuinely blocks shipping is rare enough to be worth
saying so explicitly; everything else can wait for the next stage, which will see the same code.

**2. A revision that grows the artifact is not a revision.**
Tell the author: a finding is usually answered by **deleting an over-claim, narrowing a scope, or
correcting a fact** — not by appending a qualification. Report the line count before and after. If
the artifact grew and the blocker count did not fall, say so plainly and stop the stage: the loop is
bloating, and another round makes it worse.

**3. Count, do not judge.**
Each finding carries a stable id (`B-3`) that survives rounds, so "fixed" is checkable rather than
asserted. Before each round, state: open blockers last round, how many the author claims fixed, how
many the reviewer confirms fixed, how many remain. Those four numbers decide whether to continue —
not an impression that progress is being made.

**Stop rules, applied mechanically:**

| Condition | Action |
|---|---|
| Blockers do not **net-decrease** between two consecutive rounds | stop the stage, report the counts |
| **Round 3** ends without convergence | stop the stage |
| The artifact grew while blockers held level | stop; name it as bloat |
| A reviewer raises a blocker it could have raised in round 1 | accept it this once, record that the round-1 pass was incomplete |

Stopping is a result, not a failure. It hands a human a short, specific question — which is cheaper
than a fourth round that produces a longer artifact and the same four blockers.

## Artifacts

- `outputs/code_review_final.md` — the deliverable.
- `history/verify/cycle-C/` — `diff_<label>.md`, `routes_<label>.json`, `contract_check.md`,
  `trace_tests.md`, `phase1/`, `phase2/`, `phase4/round-NN/` (one folder per verify cycle).
