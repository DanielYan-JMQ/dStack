---
name: prd-refine
description: Use to run the prd-suite refine stage — turn a PM's PRD (or a verbal description) into a precise, codebase-grounded PRD (outputs/prd_final.md) through per-repo scouts, an interactive question loop with a persistent question ledger (answered / ask-PM / assumed), and two reviewers (product completeness + codebase reality). Invoked as /eureka:prd-refine. Triggers on "agora prd refine", "refine the PRD", "finish the PRD", "ask me the PRD questions", "make the PRD precise".
---

# prd-refine — from a raw PRD to a precise one

The first working stage of the prd suite. **Claude authors** (agent A); **reviewer B** checks product
completeness and testability, **reviewer C** checks the PRD against the real code of every repo.
Before anyone writes, **scouts** (one per repo) summarise what exists. The centre of the stage is a
**question loop with you**: every question has a recommended answer backed by evidence, and every
question lives in `outputs/questions.md` with a status, so a question for the PM can wait days.

**A folder made by `/eureka:req-clarify`.** When `outputs/requirement.md` exists, the intake already
ran. Read the brief, `outputs/questions.md` and `outputs/code_facts.md` before round 1. The brief's
facts and the ledger's answered and assumed questions are settled input: build on them, cite them,
and never ask the user a question the ledger already answers. Add a new question to the ledger
(`qledger add`) only when the brief does not settle it. The brief stays as it is; the refined PRD becomes the source of truth once it is signed.

## Preconditions

- A feature scaffolded by `/eureka:prd-init` or by `/eureka:req-clarify`, with the raw PRD pasted into `inputs/prd_raw.md`
  (non-empty below its header; if empty, stop and ask the user to paste it).
- **Design links exported.** If the PRD links a claude.ai artifact (`claude.ai/artifact/…`,
  `claude.ai/code/artifact/…`) and `inputs/design/` holds no export of it, run the `artifact-export`
  skill first (see `prd-init` § A design link). Workers and reviewers cannot open the link; put the
  exported screen files in their references.
- **Resolve the config** — never read `agora.json` directly:
  ```
  resolve-config --feature-dir docs/agora/<feature> --stage refine --validate --explain --dispatch
  ```
  Show the table on the first run. `--validate` exits 4 when agent A is not a Claude preset: stop.
  If B and C resolve to the same preset, say so and suggest overriding one — two lenses from one
  model family share blind spots.
- **Suite check:** the resolved `suite` must be `prd`. Otherwise stop: this feature belongs to
  another suite (`/eureka:requirements` or `/eureka:sdd-requirements`).
- **Stage check:** the resolved `stage` must be `refine`. After sign-off the PRD is consumed by
  later stages; change it through the amend path below, not by re-running this stage.
- **Working set:** `repos` must list every repo, and this session must be able to read each one.

### Branch freshness gate

Per repo in the working set, with that repo's resolved `base_ref`:

1. Best-effort `git fetch <remote> <base>` (skip silently if offline). If the base ref already names
   a remote-tracking ref (`origin/UAT`), use it as-is and fetch its underlying branch
   (`git fetch origin UAT`).
2. `git rev-list --left-right --count origin/<base>...HEAD` (do not double an `origin/` prefix; fall
   back to `<base>...HEAD`; if neither resolves, say so and stop).
3. Report ahead/behind per repo.
4. **If any repo is behind ≥ 30 commits: stop and ask** — rebase first (recommended) or proceed;
   record the choice and the counts in `inputs/refine.md`.

## Project context (injected)

`build-context --rules-dir <project_rules_dir> …` builds each worker's slice (empty output = no
library yet; proceed without it):
- **scout for repo X** → `--codebase-scan --repo X --discovery-menu`
- **author** → `--standards --discovery-menu`
- **reviewer B** → `--standards` · **reviewer C** → `--standards --repo <each label>`

## Roles — lean orchestrator + dispatched Claude subagents

- **Orchestrator = the in-session Claude** running this skill, kept **lean**. It resolves the config,
  builds every brief with `brief`, **dispatches Claude subagents** for the scouts, the author (A) and
  reviewers B and C (scouts in parallel; B and C in parallel), reads their **receipts** and the
  **ledger** summary, runs the question loop with the user, and owns `questions.md` updates (through
  `qledger`), convergence and `agora.json.stage`. It holds **paths + summaries, not full drafts or
  reviews**.
- **Scouts** are always native Claude subagents (they need tools in the repos); a sonnet-tier model
  is enough. One per repo, read-only.
- **Author and reviewers** run in the mode `--dispatch` reports for their role (see the file bus).
- Workers are non-interactive: they **cannot ask the user**. Questions come back as ledger entries.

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

## The loop

```
0. RESUME   next round N = highest history/refine/round-NN + 1; read outputs/questions.md status.
1. SCOUT    round 1 (or when a finding proves a scout fact wrong): one scout per repo, in parallel
            → outputs/scouts/refine/scout_<label>.md          (briefs/scout.md + prompts/scout.md)
2. DRAFT    author → outputs/prd_final.md + new Q-N in outputs/questions.md
            (+ history/refine/round-NN/changes.md from round 2)  (briefs/author.md + prompts/author.md
            + the PRD standard). Orchestrator copies prd_final.md → round-NN/draft.md.
3. ASK      qledger --file outputs/questions.md list --status open --kind user
            │  (a question of kind code or run is answered from the code or a read-only probe first,
            │  and recorded with qledger answer --by "CF-N"; it never goes to the user as it is)
            ├─ blocking questions open → ASK THE USER (protocol below), record with qledger, and go
            │  back to 2 with the answers in {NEW_ANSWERS}. These Q&A passes are NOT review rounds:
            │  snapshot them in history/refine/qa-NN/ (draft.md + the asked batch + the answers).
            └─ none open (ask-pm allowed only if the user chose to continue) → 4
4. REVIEW   B ∥ C on the current draft (briefs/review.md + prompts/review_<b|c>.md + the PRD standard)
            → history/refine/round-NN/review_b.md, review_c.md
5. TRIAGE   ledger --stage-dir history/refine ingest --round N
            ├─ exit 4 (stagnation / escalation) → take it to the user; record the decision as an
            │  answered question (qledger add + answer) and continue at 2
            ├─ [question] findings → qledger add --origin <finding id>, then 3 (ASK)
            ├─ open gating findings → 2 with ledger packet --for author
            └─ GATE: pass → 6
6. CONVERGE qledger gate (exit 0) · every assumed Q-N appears in Assumptions · no [Q-N] marker left
            on a blocking question · reviewer-stats · YOUR SIGN-OFF → stage = stories.
```

## Asking the user — the question protocol

- Take the open **blocking** questions first, then non-blocking ones if a batch has room. At most
  **4 questions per AskUserQuestion call**; group questions by topic; ask the questions that unblock
  the most requirements first.
- For each question: the text from `**Question:**`; options from `**Options:**` with the recommended
  one FIRST and marked "(Recommended)"; each option's description says what changes in the PRD. The
  user can always type another answer.
- Offer "Ask the PM" as an option when a question is about business intent the user may not own.
- Record every answer at once: `qledger --file outputs/questions.md answer Q-N --answer "<text>"
  --by "user (qa-NN)"`, or `ask-pm Q-N`.
- **When only ask-pm questions block**: run `qledger … render-pm --out outputs/questions_for_pm.md`
  and ask the user: (a) stop here and send the file to the PM — the next `/eureka:prd-refine` run
  resumes when the answers are in `questions.md` or `inputs/refine.md` under `## PM answers — <date>`;
  or (b) continue on the recommended answers — then `qledger assume Q-N --answer "<recommended>"` for
  each, and the author puts every assumption into the PRD's Assumptions section.
- PM answers pasted into `inputs/refine.md`: record each with `qledger answer … --by "PM (<date>)"`
  before the next draft.

## Brief slots

Build every brief with `brief --template <this skill>/briefs/<name>.md --prepend "<label>=<static file>" … --set … --set-file … --out history/refine/round-NN/brief_<role>.md`. Static parts, in this order: the role's `prompts/*.md`, then the PRD standard (`../../modules/document/standards/prd/standard.md`, from this skill's directory: the doc module's central standards; author and reviewers), then the `build-context` output saved to a file. Example (reviewer B):

```
brief --template briefs/review.md \
  --prepend "Reviewer rules=prompts/review_b.md" --prepend "PRD Standard=../../modules/document/standards/prd/standard.md" \
  --prepend "Project context=history/refine/context_b.md" \
  --set ROLE=B --set STAGE=refine --set ROUND=2 --set ARTIFACT_PATH=docs/agora/<f>/outputs/prd_final.md \
  --set REVIEW_MODE="Delta review — …" --set REFERENCES="…/inputs/prd_raw.md; …/outputs/questions.md; …/round-01/review_b.md" \
  --set REPOS="none (product lens)" --set-file OPEN_FINDINGS=history/refine/round-02/packet_b.md \
  --set CHANGES=history/refine/round-02/changes.md --set-file DELTA=history/refine/round-02/delta.diff \
  --out history/refine/round-02/brief_review_b.md
```

| Template · slot | Value |
|---|---|
| `scout.md` · `{REPO_LABEL}` `{REPO_PATH}` | one repo of the working set |
| `scout.md` · `{STAGE}` · `{PRD_PATH}` | `refine` · `inputs/prd_raw.md` (round 1), or `outputs/prd_final.md` when a finding asks for a re-scout |
| `scout.md` · `{FOCUS}` · `{OUTPUT_PATH}` | `none`, or the finding that asked for a re-scout · `outputs/scouts/refine/scout_<label>.md` |
| `author.md` · `{FEATURE_DIR}` `{ROUND}` | the feature dir · N |
| `author.md` · `{RAW_PRD_PATH}` `{NOTES_PATH}` | `inputs/prd_raw.md` · `inputs/refine.md` |
| `author.md` · `{SCOUT_PATHS}` | every `outputs/scouts/refine/scout_<label>.md` |
| `author.md` · `{QUESTIONS_PATH}` · `{NEXT_Q}` | `outputs/questions.md` · `qledger --file outputs/questions.md next-id` |
| `author.md` · `{NEW_ANSWERS}` | the ids answered since the last draft (`qledger … list --status answered` minus those already applied), or `none` |
| `author.md` · `{OPEN_FINDINGS}` | `ledger --stage-dir history/refine packet --for author`; round 1: `none` |
| `author.md` · `{ARTIFACT_PATH}` · `{CHANGES_PATH}` | `outputs/prd_final.md` · `history/refine/round-NN/changes.md` |
| `review.md` · `{REFERENCES}` | B: `inputs/prd_raw.md`, `outputs/questions.md` · C: the scout reports, `outputs/questions.md` |
| `review.md` · `{REPOS}` | B: `none (product lens)` · C: every repo |

<!-- shared:review-brief-slots -->
### Slots of `briefs/review.md` (reviewers B and C)

| Slot | Value |
|---|---|
| `{ROLE}` | `B` or `C` |
| `{STAGE}` · `{ROUND}` | this stage's name · the round number N (file bus rule 2) |
| `{ARTIFACT_PATH}` | the deliverable: a file (`outputs/prd_final.md`, `outputs/edd.md`) or a folder (`outputs/stories/`, `outputs/plan/`) |
| `{REVIEW_MODE}` | the reviewer's FIRST review: `Full review — read the whole deliverable.` · later: `Delta review — review the change and what your open findings point to; open the full deliverable where the change needs context.` |
| `{REFERENCES}` | the stage's reference list (see this stage's slot table), plus the reviewer's own previous `review_<b|c>.md` from its second review on |
| `{REPOS}` | `<label> at <path>` for every repo, or `none (product lens)` where the stage says so |
| `{OPEN_FINDINGS}` | the output of `ledger --stage-dir history/<stage> packet --for <B|C>` (it ends with the next free id); first review: `none — first review. Next new id: B-1` (or `C-1`) |
| `{CHANGES}` | first review: `none`; later: the path of this round's `changes.md` (the answers are also inside the packet) |
| `{DELTA}` | first review: `none`; later: `diff -u` (a folder: `diff -ru`) from the round of this reviewer's previous review to `round-NN/draft.md` (`draft/`) |

## Convergence & guards

- A **round** is one DRAFT → REVIEW → TRIAGE cycle. Q&A passes do not count.
- **`max_rounds`** (resolved via the cascade) caps review rounds. At the cap: save the PRD, list the
  open findings, and stop — never ask for sign-off on an unapproved PRD.
- **Stagnation / escalation** come from `ledger` (exit 4): stop the loop and take the specific
  findings to the user — each with both sides' evidence — instead of spending another round.
- **Converge** only when the ledger prints `GATE: pass` (0 open gating findings) and
  `qledger gate` passes. Then show the user the PRD path, the decisions log, and the assumptions, and
  ask for explicit sign-off (AskUserQuestion: approve / request changes). Reviewer approval alone is
  not sign-off. On approval set `agora.json` `"stage"` = `"stories"`.

### Next step

After the user signs off and `stage` is `stories`, print the exact next commands (with the real
feature name):
- Optional, to share the PRD: `/eureka:prd-publish <feature> prd` (a Confluence page; it asks before
  publishing).
- Then: `/eureka:prd-stories <feature>` — optionally add notes to `inputs/stories.md` first.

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

Slice each review from its `## PRD Review` heading; the last two lines must be `VERDICT:` and
`BLOCKERS:`. If the anchors are missing, re-run that reviewer once; if still malformed, keep the raw
file and treat the round as NEEDS REVISION — never as an approval. The cli wrapper does this before
it writes the file (see the file bus).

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

- `outputs/prd_final.md` — the deliverable · `outputs/questions.md` — the question ledger ·
  `outputs/questions_for_pm.md` — ready to send · `outputs/scouts/refine/scout_<label>.md`.
- `history/refine/round-NN/` (review rounds) and `history/refine/qa-NN/` (question passes) —
  write-once · `history/refine/ledger.json`.
