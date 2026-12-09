---
name: prd-implement
description: Use to run the prd-suite implementation stage — implement ONE step of the signed-off step DAG per run (the next ready one, or a named ST-N) in its repo, reviewed by B (correctness + contract) and C (quality + security) on the step's own diff, mechanically contract-checked, then committed per commit_mode on the feature branch, with a story check whenever a story's last step lands. Invoked as /eureka:prd-implement. Triggers on "agora prd implement", "implement the next step", "run step ST-3", "continue the implementation".
---

# prd-implement — one step per run

**Claude implements** (agent A) one step in one repo; **reviewer B** checks correctness, scope and
the contract; **reviewer C** checks quality, security and conventions. Both review **this step's
diff only**. When the ledger prints `GATE: pass` (no open P0, no open P1 at L3 or higher), the step is **committed** (per `commit_mode`) and the run **stops**
so you can look at it. When a step completes a story, a **story check** maps every AC of that story
to evidence across all repos.

## Arguments

- none — run the next ready step (`prd-state next`).
- `ST-N` / `ST-fix-N` — run that step (its hard dependencies must be done).
- `--count N` — run up to N steps back to back; stop early on any question, stuck step, story gap,
  or `commit_mode: ask`.

## Preconditions

- **Resolve the config** — never read `agora.json` directly:
  ```
  resolve-config --feature-dir docs/agora/<feature> --stage implement --validate --explain --dispatch
  ```
  `--validate` exit 4 (agent A not Claude, or a bad `commit_mode`) → stop.
- **Suite check:** `suite` must be `prd`. **Stage check:** `stage` must be `implement` (set at plan
  sign-off, or by `/eureka:prd-verify-fix` when it adds fix steps).
- **The workspace is git-ignored** in the primary repo: `git check-ignore -q docs/agora` must succeed.
  If it does not, stop — every briefing, diff and review file would otherwise be untracked-new, fail
  the clean-tree gate, and end up in `--name-only` (so in a step commit). Fix the `.gitignore` first
  (see `/eureka:prd-init`'s git policy).
- **Pre-check once:** if `outputs/implementation_log.md` has no `## Pre-check` section, verify
  `outputs/plan/step-0.md` item by item (met / unmet / cannot verify), without changing anything, and
  record it there. Anything unmet → stop and ask whether to proceed.

## Project context (injected)

`build-context --rules-dir <project_rules_dir> --standards --repo <the step's repo label>` for the
implementer and both reviewers — the shared rules plus the rules of THIS repo only.

Seed `outputs/standing_requirements.md` at the first run if it is missing: per repo, the formatter
rule, the test and lint commands (from the deep scouts), doc-sync duties (e.g. regenerate the OpenAPI
file when routes change), "tests carry AC ids", "never weaken a test". Append new duties when a
review reveals one; never rewrite it. Paste it whole into every implementer brief.

## Roles — lean orchestrator + dispatched Claude subagents

- **Orchestrator = the in-session Claude**, kept **lean**: it picks the step, runs the git gates,
  takes the diff marker, builds briefs with `brief`, **dispatches Claude subagents** for the
  implementer (A), reviewers B and C (in parallel) and the story checker, runs the mechanical checks,
  reads **receipts** and the **ledger** summary, commits, and records progress with `prd-state`. It
  holds **paths + summaries, not full diffs or reviews**.
- The implementer is the only worker that edits code, and only in the step's repo. It never commits.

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

<!-- shared:file-bus-prd -->
## File bus — how the orchestrator and the workers communicate

Every prd stage uses this protocol. It exists so that the orchestrator stays lean, briefs never
drop a requirement, and round 2+ prompts stay small. All tools are on PATH from the plugin's `bin/`.

**1. Stable ids.** `Q-N` questions · `PRD-N` requirements · `S-N` / `S-N.AC-M` stories and their AC ·
`API-N` / `EV-N` / `DM-N` / `CFG-N` contract items · `FM-N` failure modes · `ST-N` steps · `B-N` /
`C-N` / `A-N` review findings · `FU-N` follow-ups. A message cites an id; it never pastes a whole
section. Ids are never renumbered; a retired item keeps its id and is marked `(withdrawn)`.

**2. One write-once folder per round:** `history/<stage>/round-NN/` (for implement:
`history/implement/ST-N/round-NN/`). It holds everything that round produced — `brief_<role>.md`,
`draft.md`, `changes.md`, `review_b.md`, `review_c.md` (raw CLI output as `review_b_raw.md`),
`decisions.md` (the user's calls on escalated findings), `triage.md`. Deliverables live in `outputs/`.
**Round numbering — one rule:** round N is the Nth time the deliverable goes to REVIEW. Everything
between two reviews — the author's draft, Q&A passes, mechanical bounces — belongs to the round of
the NEXT review: it overwrites only `outputs/` and writes into that same `round-NN/` folder
(`qa-KK.md`, `mechanical-KK.txt`). The orchestrator copies the deliverable to `round-NN/draft.md`
exactly once, right before REVIEW. A folder is closed (never edited again) once its reviews are in.
Every author pass counts as an attempt toward `max_rounds`, so a mechanical bounce cannot loop forever.
A reviewer's FIRST review is always a full review, whatever N is; delta review starts from its second.

**3. Briefs are built by `brief`, never written freehand.** Static parts go first with `--prepend`
in a fixed order (role rules → standard → project context), so the prompt prefix is byte-identical
from round to round and the prompt cache can reuse it. The template from this skill's `briefs/`
folder comes last and holds only the variable slots. `brief` exits 3 on an unfilled or empty slot —
write `none` when a slot has nothing. Save every brief as `history/<stage>/round-NN/brief_<role>.md`.

**4. Dispatch by mode.** `resolve-config --feature-dir <f> --stage <stage> --dispatch` gives each
role's mode:
- `native:<model>` — dispatch a Claude subagent (Agent tool) with that model hint (`opus`, `sonnet`,
  or the session model for `inherit`). Its prompt is the filled `briefs/dispatch.md` template; it
  reads the brief file and does the work itself.
- `cli` — dispatch a small wrapper subagent (a cheap tier is fine) with the same `briefs/dispatch.md`.
  It runs `run-model.sh --preset <preset> --prompt-file <brief>` (in the background for long calls),
  then **cleans** the output (slice from the review heading; keep the tail), **verifies** every cited
  `file:line` in the real repos, and **refutes** what the code disproves: it KEEPS the finding line
  and adds `- [B-4] REFUTED — <file:line that disproves it>` under `### Prior findings`, then rewrites
  the tail so it matches (`BLOCKERS:` = the gating findings still open; `VERDICT: APPROVED` when that
  is 0, with a line `(verdict adjusted by the refuter)`). It writes the cleaned file, keeps the raw
  output beside it, and returns the receipt.

  **`briefs/dispatch.md` slots** (the same in every stage): `ROLE` (e.g. `reviewer B`) · `ROUND` ·
  `FEATURE_DIR` · `MODEL` = the resolved PRESET name (`codex`, `claude-sonnet`) · `MODE` = its
  `--dispatch` value · `BRIEF_PATH` = the saved `brief_<role>.md` · `REPOS` = `label at path` for
  every repo · `WRITE_PATHS` = the exact files this worker may write · `TIMEOUT` = seconds for
  `run-model.sh` (1200 for reviews, 1800 for implementers) · `RAW_PATH` = `<output>_raw.md`, or
  `n/a (native)` · `ANCHOR` = the review heading the stage's hygiene section names, or `n/a`.

**5. Receipts, not reports.** A worker returns at most 10 lines:

```
RECEIPT <role> round <N>
STATUS: ok | failed
VERDICT: <from the tail, or n/a>
BLOCKERS: <n or n/a>
FILES: <paths written>
NOTES: <one line>
```

The orchestrator checks that `STATUS` is `ok` and every `FILES` path exists and is non-empty. A
malformed receipt or a missing file means one re-dispatch; a second failure stops the round
(`run-model.sh` exits 124 on a timeout kill and 6 on empty output — neither is ever a verdict).
The orchestrator does not read full drafts or reviews; it reads receipts and the ledger summary.

**6. The finding ledger.** After the reviews of round N:
`ledger --stage-dir history/<stage> ingest --round N`. It replays every round from disk and reports
open gating findings, unverdicted / unanswered findings, disputes, evidence problems, late-minor
findings and stagnation. Exit 4 = stagnation or an escalated dispute: stop the loop and take it to
the user, then write the user's call into `round-NN/decisions.md` as
`- [B-3] USER-WITHDRAWN — <note>` (closes it) or `- [B-3] USER-KEEP — <note>` (stays open, never
escalated again) and re-run `ledger ingest`. Exit 5 = malformed review lines: re-run that reviewer
once with a reminder of the grammar. The summary's last line is `GATE: pass` or `GATE: fail <n> (<why>)`:
decide "another round or converged" on that line alone, never on a review's `VERDICT:` word (a
review can say NEEDS REVISION with zero gating findings, and that must not buy a round). The next
round's inputs come from `ledger … packet --for author` and
`ledger … packet --for B|C` — never from pasting whole reviews.
**`needs-proof` lines at `GATE: pass`.** A blocker or P1 at `Proof: L1`/`L2` does not gate, so the
stage can pass with it open. Write each one the ledger lists to `outputs/follow_ups.md` as an `FU-N`,
with the reviewer's text and what would prove it, unless the author refuted it with a `file:line`.
Name them in the sign-off message. A lead is never dropped without a trace.

**7. Grammar the workers must follow** (the ledger parses it):
- a finding: `- [B-4] [blocker|suggestion|question|P0|P1|P2] <title> — Where: <id or file:line> — Proof: L1-L5 <how it was shown> — Why: … — Fix: …`
  — a blocker or P1 at `Proof: L1` or `L2` is tracked but does not gate (the reviewer prompt's
  "Proof level" block defines the levels; a P0 gates at any level)
  — **one defect per finding**: two defects in one line cannot be tracked, because they may be
  fixed in different rounds (a real Codex review merged a contradiction and a missing AC into one)
- a verdict on an open finding: `- [B-1] RESOLVED|UNRESOLVED-EVIDENCE|UNRESOLVED-CONCERN|WITHDRAWN|REFUTED — <evidence>`
- the author's answer, in `changes.md`: `- [B-1] FIXED|DISPUTED|NEEDS-USER — <where / evidence>`
- the review tail, last two lines: `VERDICT: …` and `BLOCKERS: <n>`

**8. Evidence rules.** `DISPUTED`, `WITHDRAWN` and `REFUTED` must cite evidence (a `file:line`, a
stable id, a `§` section, or a test result). Without it the dispute does not count and the finding
stays open. When the author disputes with evidence and the reviewer keeps the finding open with only
a concern, the ledger escalates to the user at once — a user decides, not another round. From round
2, a NEW non-gating finding is `late-minor`: it goes to the follow-ups, not to the author.

**9. Delta review from round 2.** A reviewer gets its packet, the author's `changes.md`, and
`diff -u history/<stage>/round-<N-1>/draft.md history/<stage>/round-<N>/draft.md` — plus the PATH of
the full deliverable to read where the change needs context. A text-only preset (one that cannot
open files) gets the full deliverable inline instead of the path.

## One run

**In this stage the deliverable is code, not a draft**, so rule 9's delta is `round-RR/delta.md`:
this round's code changes only, from `plan-diff --since round-RR/marker_round_<label>.json` (step 5
below). The full step diff `round-RR/diff.md` is the context path. There is no `draft.md` here.

```
1. PICK       step = argument, or `prd-state --feature-dir <f> next`
              exit 5 → every step is done: set stage = verify, print the Next step, stop
              exit 4 → blocked behind a stuck step: report which, stop
              `prd-state status` → show the table once at the start of the run
2. GIT GATES  in the step's repo only, in this order:
              • clean tree (when commit_mode is not off): `git -C <repo> status --porcelain` empty.
                Dirty → ask: stash it / commit it yourself / continue with commit_mode ask for this
                run. "Continue" is offered ONLY when no dirty file is in the step's Files table — the
                commit stages whole files, so a user's unrelated hunks in a file the step edits would
                land in the step commit. The step commit takes exactly the files changed since the
                marker, so unrelated edits must not be in the tree — and a branch switch must not
                carry them over.
              • branch: name = resolved `feature_branch`, or `feature/<feature>` when empty. Not on
                it → ask once per repo, then `git -C <repo> switch <branch>` (it exists) or
                `git -C <repo> switch -c <branch> --no-track <base_ref>` (new — it must never track
                the base branch; the first push later sets its own upstream). Never push.
3. START      prd-state start ST-N · marker (only if missing — a resumed step keeps its marker):
              plan-diff --repo <path> --mark > history/implement/ST-N/marker_<label>.json
4. IMPLEMENT  round R (history/implement/ST-N/round-RR/): from round 2, first save the round marker
              plan-diff --repo <path> --mark > round-RR/marker_round_<label>.json
              implementer ← briefs/implementer.md +
              prompts/implementer.md + context; OPEN_FINDINGS = `ledger … packet --for author`
              (round 1: none); LAST_TEST_OUTPUT = previous round's test_output.txt (round 1: none)
5. MECHANICAL plan-diff --repo <path> --since <marker> --label <label> > round-RR/diff.md
              round 2+: plan-diff --repo <path> --since round-RR/marker_round_<label>.json \
                          --label <label> > round-RR/delta.md   (only this round's fixes)
              plan-diff … --name-only → files outside the step's Files table go to {MECHANICAL}
              (a scope signal for the reviewers, not an automatic blocker)
              comment-ratio --repo <path> --since <marker> → its flagged lines go to {MECHANICAL}
              (comment bloat; reviewer C turns it into one P2, never a new round)
              step Implements an API-N and the repo is Laravel:
                php artisan route:list --json > round-RR/routes.json   (run in that repo)
                contract-check --edd outputs/edd.md --routes <label>=round-RR/routes.json --only <ids>
              step Consumes an API-N: contract-check --edd outputs/edd.md --consumer <label>=<path> --only <ids>
              a contract error → straight back to 4 as a blocker (no review this round)
6. REVIEW     B ∥ C (briefs/review.md + prompts/review_<b|c>.md) on round-RR/diff.md
7. TRIAGE     ledger --stage-dir history/implement/ST-N ingest --round R --metric score
              ├─ exit 4 → the user decides (with both sides' evidence); record it; continue
              ├─ GATE: fail and R < cap → 4 with the author packet
              ├─ R reaches the cap (3 rounds, or max_rounds if lower) → prd-state stuck ST-N
              │  --reason "<open findings>"; stop and report — the user retries (`start --force`),
              │  amends the step, or changes the plan
              └─ GATE: pass (no gating P0/P1 — open P2s and needs-proof leads go to the follow-ups) → 8
8. COMMIT     stage exactly the step's files, in any shell and with spaces in paths:
                plan-diff --repo <path> --since <marker> --name-only --null | xargs -0 git -C <path> add -A --
              (never `git add $files` — zsh does not split an unquoted variable, and one bad pathspec
              aborts the whole add). `-A` also stages a deleted or moved file.
              auto → then git -C <repo> commit -m "<the step's Commit message>"
              ask  → show the file list and the message, commit on yes
              off  → leave it uncommitted
              The message is the step's `**Commit message:**`; when publish.json has Jira keys for the
              stories the step delivers, add one body line `Refs: PROJ-121, PROJ-122` — the ONLY trailer
              allowed (no `Co-authored-by`, no `Generated with`, nothing that names an assistant).
              `ask` answered "no" → leave the change uncommitted and record the step done without
              `--commit` (as for `off`); say that the next step's clean-tree gate will need it
              committed or stashed.
              No AI attribution, no trailers, no push. Check that the commit exists
              (`git -C <repo> log -1 --format=%h`, and `git -C <repo> status --porcelain` shows none of
              the step's files) BEFORE recording it — a failed add/commit must never be marked done:
              prd-state done ST-N --commit <label>:<short sha>   (no --commit when off)
              Record the step (rounds, open P2s as follow-ups, the commit) in outputs/implementation_log.md.
9. STORIES    for every `STORY READY: S-N` line from prd-state done:
              prd-trace --check tests --repo <label>=<path> … (every repo) → the lines for S-N
              story checker ← briefs/story_check.md + prompts/story_check.md
              → outputs/story_checks/S-N.md; read ONLY its RESULT / NOT-MET lines
              MET  → prd-state story-checked S-N --result met
              GAPS → ask the user per NOT-MET AC: add a fix step, or defer it to
                     outputs/follow_ups.md (FU-N). A fix step is written by one author subagent (agent
                     A's model) from `prd-verify-fix/prompts/remediation_plan.md`, with the NOT-MET
                     lines of the story check as the accepted findings → outputs/plan/step-fix-N.md
                     (one per repo). Run plan-graph --strict and prd-trace --check plan, SHOW the step
                     file to the user, and only after their yes does prd-state pick it. Then
                     prd-state story-checked S-N --result gaps
              Show the "Manual checks for you" list from the file to the user.
10. STOP      run `prd-state next`: exit 5 (every step done, fix steps included) → set agora.json
              "stage" = "verify" NOW, before printing anything, so the printed /eureka:prd-verify is
              accepted. Then print: the step, its commit, the review rounds, story results, the
              `prd-state status` summary, and the Next step. With --count, go back to 1 until N
              steps are done.
```

## Brief slots

Build every brief with `brief` (`--prepend` the role's `prompts/*.md`, then `outputs/standing_requirements.md` for reviewers, then `build-context --standards --repo <label>` saved to a file; `--out history/implement/ST-N/round-RR/brief_<role>.md`).

| Template · slot | Value |
|---|---|
| `implementer.md` · `{STEP_ID}` `{ROUND}` · `{STEP_PATH}` | `ST-N` · R · `outputs/plan/step-N.md` |
| `implementer.md` · `{REPO_LABEL}` `{REPO_PATH}` · `{READONLY_REPOS}` | the step's repo · every other repo as `<label> at <path>` |
| `implementer.md` · `{LANDED_STEPS}` | the done steps from `prd-state status` with their commits, or `none` |
| `implementer.md` · `{NOTES_PATH}` · `{RATIFIED}` | `inputs/implement.md` · the ratified lines of `inputs/verify.md`, or `none` |
| `implementer.md` · `{STANDING_REQUIREMENTS}` | `--set-file` of `outputs/standing_requirements.md` (the whole file) |
| `implementer.md` · `{VERIFY_COMMANDS}` | the step's `#### Tests & Verification` commands plus the repo's lint/format command |
| `implementer.md` · `{MECHANICAL}` | the `contract-check` / scope lines that bounced the last attempt, or `none` |
| `implementer.md` · `{OPEN_FINDINGS}` · `{LAST_TEST_OUTPUT}` | `ledger --stage-dir history/implement/ST-N packet --for author` · the previous round's `test_output.txt` (round 1: `none` for both) |
| `implementer.md` · `{WORKING_NOTES_PATH}` `{CHANGES_PATH}` `{TEST_OUTPUT_PATH}` | `round-RR/working_notes.md` · `round-RR/changes.md` (round 1: `not needed in round 1`) · `round-RR/test_output.txt` |
| `review.md` · `{ROLE}` `{STEP_ID}` `{ROUND}` `{STEP_PATH}` | `B`/`C` · as above |
| `review.md` · `{REPO_LABEL}` `{REPO_PATH}` `{READONLY_REPOS}` `{LANDED_STEPS}` | as above |
| `review.md` · `{DIFF_PATH}` · `{WORKING_NOTES_PATH}` | `round-RR/diff.md` (`plan-diff --since <marker>`) · this round's working notes |
| `review.md` · `{DELTA_PATH}` | round 2+: `round-RR/delta.md` (`plan-diff --since round-RR/marker_round_<label>.json`); round 1: `none` |
| `review.md` · `{MECHANICAL}` | this round's `contract-check` result, the files outside the step's Files table and the `comment-ratio` lines, or `none` |
| `review.md` · `{OPEN_FINDINGS}` | `ledger … packet --for <B|C>`; first review: `none — first review. Next new id: B-1` |
| `story_check.md` · `{STORY_ID}` `{STORY_PATH}` | `S-N` · `outputs/stories/S-N.md` |
| `story_check.md` · `{STEPS}` · `{REPOS}` | the step files that deliver it (with commits) · every repo |
| `story_check.md` · `{TEST_EVIDENCE}` · `{OUTPUT_PATH}` | the `prd-trace --check tests` lines for this story · `outputs/story_checks/S-N.md` |

## Convergence & guards

- **Round cap per step:** 3 rounds (or `max_rounds` if it is lower). Late "find more" pressure mostly
  adds noise; a step that does not converge in 3 rounds needs a human decision, not a 4th round.
- **Stagnation / escalation:** `ledger` exit 4 (weighted score P0=100 · P1=10 · P2=1 did not go down
  over 2 rounds, or an evidence-vs-concern dispute) → stop the step and ask the user.
- **A step converges** when both reviewers approve (no open P0, no open P1 at L3+). Open P2s and leads become follow-ups in
  `outputs/follow_ups.md`.
- **Never commit a step that did not converge**, never commit files outside the step's diff, never
  push, never commit in a repo other than the step's.
- If a reviewer keeps failing, the step cannot converge on one reviewer: stop and ask the user to fix
  or swap the preset (`stages.implement` override).

### Next step

At the end of every run, print the exact next command (with the real feature name):
- more steps ready → `/eureka:prd-implement <feature>` (and name the step it will pick:
  `prd-state next`), or `/eureka:prd-implement <feature> --count <n>` to run several;
- a stuck step → the decision the user must make, then `/eureka:prd-implement <feature> ST-N`;
- every step done (`stage` now `verify`) → `/eureka:prd-verify <feature>` — optionally add focus areas
  to `inputs/verify.md` first. Remind the user that the flow never pushes: push each repo's feature
  branch and open the pull requests yourself.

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

Slice each review from its `## Implementation Review` heading; the last two lines must be `VERDICT:`
and `BLOCKERS:` (P0 + P1 at L3+). Missing anchors → re-run once; still malformed → keep the raw file, treat the
round as NEEDS REVISION, never as an approval.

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

<!-- shared:receiving-review -->
## Answering a reviewer — verify before you revise

Adapted from `superpowers:receiving-code-review`. Its core rule is the one this plugin needs most:
**verify before implementing, ask before assuming, technical correctness over social comfort.**

A reviewer here is a model reading a diff or an artifact. It is fluent, confident, and wrong often
enough that acting on every finding is a defect source of its own. Observed in real runs: a reviewer
reasoned from a spec instead of opening the file and reported a claim the code disproved; another
read a cited line without its enclosing guard and inverted the conclusion. Both would have been
"fixed" into the artifact by an author who treated findings as instructions.

So for every finding, in this order:

1. **Read it all** before reacting. Do not start revising at finding one.
2. **Restate** the technical claim in your own words. If you cannot, you do not understand it yet.
3. **Verify it against the real code.** Open the file. Read the whole enclosing block, not the cited
   line — a guard three lines above has already inverted two findings in this plugin's history.
4. **Decide**: is it true *in this codebase*? Not in general — here.
5. **Respond** with the technical reason, or push back with evidence.
6. **Revise one finding at a time**, and re-check after each.

**Use the proof level** (`Proof: L1`–`L5`, defined in the reviewer prompts). At L1 or L2 the
reviewer did not trace the failure, so step 3 is all yours, and the finding does not gate. At L3,
follow the reviewer's path and check each step. At L4, run the command again before you trust it.
When the stage converges with leads still at L1 or L2 (the ledger's `needs-proof` lines, or the
`## Needs proof` section in verify), name each one in the sign-off message and write it to the
follow-ups (`outputs/follow_ups.md` as an `FU-N`; in `sdd-implement`, the task's follow-ups in
`implementation_notes_final.md`), unless you refuted it with a `file:line`. A lead is never dropped without a trace.

**Forbidden responses.** Never write "You're absolutely right", "Great point", or "Let me implement
that now" before step 3. Performative agreement is how an unverified finding becomes a change.

**A refuted finding is recorded, not silently dropped.** If the code disproves it, say so with the
`file:line` that disproves it and close it as refuted. The next round must not re-raise it, and a
reader must be able to see it was considered.

**Three failure modes, named so they can be told apart:**

| | What it means | What to do |
|---|---|---|
| Wrong premise | the condition it depends on does not hold here | refute with evidence, close it |
| Right premise, wrong fix | the concern is real, the proposed change makes it worse | state the concern, propose the alternative |
| Right, but out of scope | real, unrelated to this stage | record it as a follow-up, do not widen the artifact |

**Growing the artifact is not converging it.** If a round answers findings by adding qualifications
and the blocker count does not fall, the artifact is bloating. Say so and stop the stage rather than
running another round.

<!-- shared:root-cause-first -->
## If the work is a bug: root cause before anything else

Adapted from `superpowers:systematic-debugging`, whose iron law is:

```
NO FIXES WITHOUT ROOT CAUSE INVESTIGATION FIRST
```

A bug has no product ambiguity to resolve. It has a cause, and the cause is in the code. Writing a
specification for a defect before anyone has found why it happens produces a long document about
symptoms — a real run spent four rounds growing a 345-line requirements artifact for a checkbox that
did not save, without once naming the line responsible.

So when the input is a **bug**, before any artifact is drafted:

1. **Read the error exactly.** The message, the whole stack trace, the line numbers. Not a summary
   of it.
2. **Reproduce it**, or state plainly that you could not and what you would need to.
3. **Find the line.** Name the file and line where the behaviour diverges from what was expected.
4. **Explain the mechanism** in one or two sentences: why that line produces this symptom.

Only then write the artifact, and keep it proportional: the defect, the root cause with its
`file:line`, the fix, and a regression test that **fails before the fix**. A bug artifact that does
not name a `file:line` is not finished, however many review rounds it has survived.

**A symptom fix is a failure, not a shortcut.** If the investigation cannot find the cause, say that,
and say what you would need — a reproduction, a log, access to an environment. Do not patch the place
the symptom appears and call it done.

<!-- shared:test-first -->
## The test must fail first

Adapted from `superpowers:test-driven-development`, whose core principle is:

```
If you didn't watch the test fail, you don't know if it tests the right thing.
```

A test written after the code, or written and never seen red, proves only that it passes. It can
assert the wrong thing, assert nothing, or silently not run at all, and every one of those looks
identical to a passing suite.

So in every task or step that changes behaviour:

1. Write the test first.
2. **Run it and watch it fail**, for the reason you expect. A test that fails with an import error or
   a typo has not demonstrated anything.
3. Write the minimum code that makes it pass.
4. Run it again and watch it pass.

Report the red run as well as the green one. "Tests pass" on its own is not evidence that anything is
covered — it is the same sentence a suite with no relevant test would produce.

**For a bug fix this is not optional.** The regression test must fail on the unfixed code. If it
passes before the fix, it does not test the defect, and the defect can return without anything going
red.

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

- Code and one commit per step in the step's repo, on the feature branch.
- `outputs/progress.json` (prd-state) · `outputs/implementation_log.md` · `outputs/standing_requirements.md` ·
  `outputs/story_checks/S-N.md` · `outputs/follow_ups.md`.
- `history/implement/ST-N/marker_<label>.json` · `history/implement/ST-N/round-RR/` (briefs, diff.md,
  working_notes.md, changes.md, test_output.txt, review_b.md, review_c.md) · `history/implement/ST-N/ledger.json`.
