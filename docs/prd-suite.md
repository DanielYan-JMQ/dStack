# The `prd-*` suite — design

**Date:** 2026-09-23
**Status:** built (first version). Offline suite green; prompts tested with real models on a
fixture feature (§9). Not yet run on a real feature.

## 1. What it is for

The `prd-*` suite takes a PM's PRD (or a verbal description) to reviewed, committed code across
**several repos**. The target case is one Laravel backend repo and one React frontend repo. It also
works with more backends.

It is the third suite in the plugin, next to the classic suite (`/eureka:init` …) and the SDD suite
(`/eureka:sdd-init` …). A feature lives its whole life in one suite. `"suite": "prd"` in `agora.json`
marks a prd feature, and every prd stage refuses a feature from another suite.

### The flow

```
prd-init ─▶ prd-refine ─▶ prd-stories ─▶ prd-edd ─▶ prd-plan ─▶ prd-implement ─▶ prd-verify ─▶ [prd-verify-fix] ─▶ done
               │              │              │                    one step per run;
               ▼              ▼              ▼                    a story check runs when the
         prd-publish    prd-publish    prd-publish                last step of a story lands
         prd            stories        edd
         (Confluence)   (Jira)         (Confluence)
```

| # | Command | You give | It produces |
|---|---|---|---|
| 0 | `/eureka:prd-init <feature>` | repos, Jira and Confluence keys | the workspace `docs/agora/<feature>/` |
| 1 | `/eureka:prd-refine <feature>` | the PRD in `inputs/prd_raw.md`, answers to questions | `outputs/prd_final.md`, `outputs/questions.md` |
| 2 | `/eureka:prd-stories <feature>` | optional notes | `outputs/stories/S-N.md` + `index.md` |
| 3 | `/eureka:prd-edd <feature>` | optional design constraints | `outputs/edd.md` (with the cross-repo contract) |
| 4 | `/eureka:prd-plan <feature>` | optional notes | `outputs/plan/plan.md` + `outputs/plan/step-N.md` |
| 5 | `/eureka:prd-implement <feature> [ST-N]` | review of each step | code + one commit per step, `outputs/story_checks/S-N.md` |
| 6 | `/eureka:prd-verify <feature>` | optional focus areas | `outputs/code_review_final.md` |
| 7 | `/eureka:prd-verify-fix <feature>` | a decision per finding | fix steps, ratified findings, follow-ups |
| — | `/eureka:prd-publish <feature> prd\|stories\|edd` | a confirmation | Confluence pages / Jira stories |

`agora.json.stage` moves `refine → stories → edd → plan → implement → verify → done`; verify-fix
runs while it is `verify` or `done`, and sets it back to `implement` when it adds fix steps.

## 2. Decisions and why

The first seven decisions were made with the owner during brainstorming. The owner delegated the
rest to Claude while away. Each one records the reason, so it can be reversed.

| # | Decision | Reason | Decided by |
|---|---|---|---|
| D1 | Suite prefix `prd-` | The flow starts from a PRD, and every command says so. | owner |
| D2 | The unit of implementation is **one step**, not one story | Stories are product-facing and often UI-shaped. Steps come from the EDD. They do not map 1:1. | owner |
| D3 | Each step touches **exactly one repo** | Then a cross-repo dependency is a plain DAG edge, and each review diff and commit covers one repo. | Claude (proposed, owner agreed) |
| D4 | Jira gets **stories only**, under an Epic the owner creates by hand | Owner choice. The Epic key is a feature setting (`jira.epic_key`). | owner |
| D5 | One `prd-publish` skill does all Jira and Confluence writes | The Atlassian logic lives in one place. It always shows a preview and asks first, because a publish is outward-facing. | owner |
| D6 | `commit_mode` = `auto` \| `ask` \| `off`, and the flow commits after a step passes review | Owner choice: commit by default, with the option to turn it off. Commits follow the global rules: no AI attribution, small, and the branch tracks its own remote. | owner |
| D7 | The revised PRD uses one **fixed template** | Stories and the EDD cite `PRD-N` numbers, so the shape must be stable. | owner |
| D8 | Questions run in **chat + a question ledger** (`questions.md`) | Some questions only the PM can answer. The ledger keeps them (`ask-pm`) across sessions. | owner |
| D9 | The workspace lives in the **primary repo** (`repos[0]`) | This is the current convention, and every existing tool keeps working. | owner |
| D10 | **Backend first by default.** A React step that consumes an API depends on the Laravel step that serves it, unless the edge is marked `contract-only` | The frontend is then built against the real API, but a mock-first step is still possible when it is safe. | owner |
| D11 | A **story check** runs when a story's last step lands, plus a full verify at the end | You learn early that a story is incomplete, and the final verify still sees cross-story problems. | owner |
| D12 | Agents: global A/B/C, with an optional per-stage override (`stages` map) | You can use a stronger model for one stage only, and the roles stay fixed. | owner |
| D13 | Build a new suite on the shared `bin/` tools (approach A) | SDD and classic stay untouched and keep their tests. | owner |
| D14 | Per-round files are written **once** into `history/<stage>/round-NN/` | The SDD suite writes a working copy and then snapshots it, and the snapshot step is easy to forget. Here there is one place per round. | Claude |
| D15 | Reviews carry **stable finding IDs** (`B-3`), and a `ledger` tool tracks them | Round 2+ prompts get only the open findings and the change. Stagnation is computed, not judged. See §4. | Claude |
| D16 | Every subagent brief is filled by `bin/brief`, which **fails on an empty slot** | The rule "fill every slot" was prose before. PROJ-57 showed that dropped slots cause repeat defects. | Claude |
| D17 | **Scouts**: one read-only subagent per repo writes a short, cited summary of what exists | One author that reads two repos fills its context fast. A scout compresses each repo once, and the author and reviewers reuse it. | Claude |
| D18 | **Questions before reviews** in `prd-refine` | A reviewer call on a draft with open blocking questions is wasted, because the answers change the draft. | Claude |
| D19 | **Mechanical gates before model gates**: `prd-trace`, `plan-graph --strict` | A structural defect (a PRD requirement no story covers, a cycle in the DAG) costs no model call to find. | Claude |
| D20 | Implement runs **one step per invocation** by default (`--count N` runs more) | Owner wants to review each step. One run = one reviewable commit. | Claude, from D2 |
| D21 | Implement requires a **clean tree** in the step's repo when `commit_mode` is not `off` | The commit contains exactly the files changed since the step's marker, so nothing else may be dirty. | Claude |
| D22 | The feature branch has the same name in every repo (`feature_branch`, empty = `feature/<feature>`). It is created `--no-track` from that repo's base ref | The global rule: a branch never tracks the branch it was cut from. | Claude |
| D23 | Only this suite gets the new config keys (`SUITE_DEFAULTS["prd"]`) | SDD and classic features see no new keys, so their behavior cannot change. | Claude |
| D24 | **Evidence-typed verdicts.** `DISPUTED`, `WITHDRAWN`, `REFUTED` must cite evidence; a reviewer keeps a disputed finding open with `UNRESOLVED-EVIDENCE` or `UNRESOLVED-CONCERN`; concern-vs-evidence escalates to the user at once | Forced agreement drops real bugs; typed verdicts that must cite code raised F1 from 0.457 to 0.533 in the adversarial-review study (research, §10). | Claude, from research |
| D25 | **Refuter pass**: the cli wrapper marks a finding the code disproves as `REFUTED` (kept in the ledger, closed) | Fewer wasted fix rounds on false positives; nothing is silently dropped. | Claude, from research |
| D26 | **Late-finding gate + step round cap 3.** From round 2 a new non-gating finding is `late-minor` (to follow-ups); a step gets at most 3 rounds | "Find more" pressure halves signal-to-noise; repair loops gain little after 2–4 rounds. | Claude, from research |
| D27 | **Executable contract** — `contract-check` compares EDD `API-N` with `php artisan route:list --json` and with the frontend call sites | Drift between repos is the main multi-repo failure, and each repo's own review cannot see it. | Claude, from research |
| D28 | **AC ids in tests** — `prd-trace --check tests` requires every story AC id to appear in a test (or be MANUAL) | Makes "is the story really done" checkable per AC. | Claude, from research |
| D29 | **Cache-stable briefs** — static rules first (`brief --prepend`), variable slots last | Reviewer calls repeat every round; a byte-identical prefix is reused by the prompt cache. | Claude, from research |
| D30 | **Compact reviewer packets** — id, severity, title, the author's answer, and a pointer to the full text | Measured: the first packet design made round-2 briefs 23 KB, more than the old approach; compact packets brought it to 17 KB, of which ~7 KB is the cacheable prefix (§9). | Claude, from an experiment |
| D31 | **One defect per finding** | Measured: Codex merged two planted defects into one finding; two defects in one id cannot be tracked when they are fixed in different rounds (§9). | Claude, from an experiment |
| D32 | **Native vs cli dispatch** (`resolve-config --dispatch`) — a Claude preset on the session account runs as a native subagent with a model hint; any other preset through `run-model.sh` | A native subagent is cheaper and faster than a headless `claude -p`, and keeps its tools. | Claude |

## 3. Workspace layout

```
docs/agora/<feature>/                 # in the primary repo (repos[0]); git-ignored
  README.md                           # stage guide + quick-run menu
  agora.json                          # "suite": "prd", "stage": ..., every inheritable key empty
  inputs/
    prd_raw.md                        # paste the PM's PRD or your own words here
    refine.md stories.md edd.md plan.md implement.md verify.md   # your notes per stage
  outputs/
    prd_final.md                      # the revised PRD (fixed template, PRD-N ids)
    questions.md                      # the question ledger (Q-N ids)
    questions_for_pm.md               # rendered list of ask-pm questions, ready to send
    scouts/<stage>/scout_<repo>.md    # per-repo codebase summaries (refine, edd)
    stories/S-N.md, stories/index.md  # stories (S-N ids, AC ids S-N.AC-M)
    edd.md                            # the EDD (API-N, DM-N, EV-N, CFG-N ids)
    plan/plan.md, plan/step-N.md      # the step DAG (ST-N ids)
    progress.json                     # step and story state (written by prd-state)
    standing_requirements.md          # duties every step must honor
    story_checks/S-N.md               # AC → evidence matrix per story
    code_review_final.md              # final verify result
    follow_ups.md                     # deferred findings (FU-N)
    publish.json                      # Jira keys, Confluence page ids, content hashes
  history/
    <stage>/round-NN/                 # WRITE-ONCE: everything one round produced
      brief_<role>.md                 # the exact brief each worker got
      draft.md                        # snapshot of the deliverable at this round
      changes.md                      # author's per-finding responses
      review_b.md review_c.md         # reviews (cleaned); *_raw.md for raw CLI output
      triage.md                       # the orchestrator's decision for the round
    <stage>/ledger.json               # finding ledger for the stage (bin/ledger)
    implement/ST-N/marker.json        # plan-diff marker per step (per repo: marker_<repo>.json)
    implement/ST-N/round-NN/          # per-step rounds
```

## 4. How agents communicate: the file bus

This is the core of the suite. Earlier runs (PROJ-42, PROJ-49, PROJ-57) showed six problems:

1. The orchestrator writes a brief freehand and drops a requirement from one brief to the next.
2. Round 2+ prompts append the reviewer's whole previous review plus the whole draft. The prompts
   grow every round.
3. The reviewer must find its own old blockers in prose. A dropped blocker goes unnoticed.
4. "Stagnation" is a judgment call by the orchestrator.
5. The orchestrator reads full reviews and fills its context over a long loop.
6. Reviewers cite `file:line` locations that do not exist.

The prd suite answers each one with a file convention and a small tool.

### 4.1 Stable IDs for everything

| Prefix | Thing | Defined in |
|---|---|---|
| `Q-N` | a question | `outputs/questions.md` |
| `PRD-N`, `PRD-N.AC-M` | a requirement and its acceptance criteria | `outputs/prd_final.md` |
| `S-N`, `S-N.AC-M` | a story and its AC | `outputs/stories/S-N.md` |
| `API-N`, `EV-N`, `DM-N`, `CFG-N` | contract items: endpoint, event, data-model change, config/flag | `outputs/edd.md` |
| `FM-N` | a failure mode | `outputs/edd.md` |
| `ST-N`, `ST-fix-N` | a step | `outputs/plan/step-N.md` |
| `B-N`, `C-N`, `A-N` | a review finding by reviewer B, C or A | reviews + `history/<stage>/ledger.json` |
| `FU-N` | a deferred follow-up | `outputs/follow_ups.md` |

A message refers to an ID and never quotes a whole section. IDs are never renumbered. A withdrawn
item keeps its number and is marked `(withdrawn)`.

### 4.2 Briefs are filled by a tool, not written freehand

Every worker gets a brief built by `bin/brief` from a template file in the skill's `briefs/` folder:

```
brief --template <skill>/briefs/review_b.md \
      --set FEATURE_DIR=docs/agora/x --set ROUND=2 \
      --set-file OPEN_FINDINGS=<(ledger ... packet --for B) \
      --append "Reviewer rules=<skill>/prompts/review_b.md" \
      --out history/refine/round-02/brief_review_b.md
```

`brief` exits 3 when a `{SLOT}` is left unfilled, or when a slot value is empty. "Nothing here" must be
written as `none`. The filled brief is saved in the round folder, so the record shows exactly what
each worker saw.

### 4.3 Receipts, not reports

A worker writes its artifact to disk and returns a **receipt** of at most 10 lines to the
orchestrator:

```
RECEIPT review_b round 2
STATUS: ok
VERDICT: NEEDS REVISION
BLOCKERS: 2
FILES: history/refine/round-02/review_b.md
NOTES: B-4 new (PRD-3 AC-2 not testable); B-1 resolved
```

The orchestrator holds paths, receipts and the `ledger` summary. It does not read full drafts or
reviews.

### 4.4 The finding ledger (`bin/ledger`)

Reviews use one line grammar for findings:

```
- [B-4] [blocker] PRD-3 AC-2 is not testable — Where: prd_final.md PRD-3 — Why: "fast" has no value — Fix: state a limit
- [B-5] [suggestion] ...
- [B-6] [question] Can a recruiter invite to a closed job? — Unblocks: PRD-3 scope
```

Severity is `blocker` / `suggestion` / `question` in the document stages, and `P0` / `P1` / `P2` /
`suggestion` in implement and verify. From round 2 on, each review also has a `### Prior findings`
section with one verdict per open finding:

```
- [B-1] RESOLVED — PRD-2 AC-1 now names the 500-row limit
- [B-2] UNRESOLVED — still says "appropriate error"
- [B-3] WITHDRAWN — the scout shows the column exists
```

The author answers every open finding in `changes.md`, by ID:

```
## Changes (Round 3)
- [B-2] FIXED — PRD-4 AC-2 now shows the exact message
- [C-1] DISPUTED — backend:app/Models/Invite.php:40 already has the status column
- [B-6] NEEDS-USER — asked as Q-9
```

`ledger ingest` reads a round folder and updates `history/<stage>/ledger.json`. It reports:

- the open gating findings per reviewer, the new ones, and the resolved ones;
- **unverdicted** findings: open findings the reviewer did not verdict (the reviewer skipped one);
- **unanswered** findings: open findings the author did not answer in `changes.md`;
- **disputes**: the author said `DISPUTED` and the reviewer kept it `UNRESOLVED`. After 2 rounds, a dispute goes to the user;
- a **tail mismatch**: the review's `BLOCKERS:` line differs from the ledger count;
- **stagnation**: the gating count did not go down over 2 rounds (implement uses the weighted score P0=100 · P1=10 · P2=1, over the same 2 rounds, inside a hard cap of 3 rounds per step);

`ledger packet --for B` prints only B's open findings, the author's answers to them, and the next free
ID (`B-7`). `ledger packet --for author` prints every open gating finding and question. These packets
replace "append your whole previous review" from the SDD suite.

### 4.5 Delta review from round 2

A reviewer in round N gets:

1. its role rules (the prompt file);
2. its packet (`ledger packet --for B`);
3. the **change**: `diff -u` of the deliverable between round N-1 and round N;
4. the author's `changes.md`;
5. the **path** of the full deliverable, to read where the change needs context.

It re-reviews only the changed parts and the parts its open findings point to. A new finding on
unchanged text needs one line on why it was missed before. A text-only preset (`antigravity`)
cannot open files, so it gets the full deliverable inline instead of a path.

### 4.6 Inline or menu

| Inline (the worker must use it) | Menu (paths; the worker reads on demand) |
|---|---|
| role rules, the standard, the packet, the change | the full deliverable, scouts, `discovery/` docs |
| the AC and contract items a step implements (in the step file) | the EDD, other steps, other stories |
| standing requirements, verification commands | the raw PRD after refine |

### 4.7 Scouts compress each repo once

A scout is a read-only Claude subagent for one repo. It writes `outputs/scouts/<stage>/scout_<repo>.md`
with a fixed shape. The shape covers entities and tables, routes and endpoints, screens and
components, permissions, similar existing features, and conflicts with the PRD. Every fact carries
`<repo>:<path>:<line>`. The author reads the scouts instead of scanning two repos. Reviewers
spot-check at least 3 cited facts instead of scanning again. A wrong fact is a blocker against the
scout, and a new scout run fixes it.

### 4.8 Mechanical gates run before model gates

| Gate | Where | Fails when |
|---|---|---|
| `prd-trace --check stories` | prd-stories | a PRD requirement no story covers; a story citing an unknown PRD id; a story with fewer than 2 or more than 8 AC |
| `prd-trace --check plan` | prd-plan | a story AC no step delivers; an unknown `Implements:` / `Consumes:` / `Delivers:` id; a contract item no owner step implements; a consumer step that does not depend on the owner step (backend-first rule) |
| `plan-graph --strict` | prd-plan | a missing `Repo:`; an unknown dependency; a cycle; an undeclared shared file; a step with no Files table |
| `ledger ingest` | every loop | stagnation, disputes, unverdicted or unanswered findings |

A round that fails a mechanical gate goes back to the author without a model review. It still counts
toward `max_rounds`.

## 5. Stage by stage

### 5.0 `prd-init`

Scaffolds the workspace. It checks the git policy (`docs/agora/` is git-ignored). It resolves the
working set: `repos` must have one entry per repo, with a label and a path, and the first entry is
the primary. It checks that every path is a git repo, and it runs the branch freshness gate per repo.
It asks for the Jira project key, the Epic key and the Confluence space (all optional until publish).
It reminds the user to start Claude with `--add-dir <path>` for each non-primary repo.

### 5.1 `prd-refine` — the precise PRD

```
LOAD ─▶ SCOUT (one per repo, parallel) ─▶ DRAFT (author: prd_final.md + new Q-N in questions.md)
          ▲                                  │
          │                                  ▼
          │                         open blocking questions? ──yes──▶ ASK (≤4 per batch, each with a
          │                                  │ no                      recommended answer from the scouts)
          │                                  ▼                         record in questions.md ─▶ DRAFT
          │                       REVIEW B (product) ∥ C (codebase reality)
          │                                  │
          │                                  ▼
          └──── scout fact wrong ◀──── TRIAGE (ledger ingest) ──▶ blockers ─▶ DRAFT
                                             │ both approve, no open questions
                                             ▼
                                   user signs off ─▶ stage = stories
```

- **Question statuses:** `open`, `answered`, `ask-pm`, `assumed`. An `ask-pm` question blocks sign-off
  unless the user turns it into `assumed`, and then the assumption goes into the PRD's Assumptions.
- When questions are `ask-pm`, the stage writes `outputs/questions_for_pm.md` and can stop. The next
  run reads the PM's answers from `questions.md` or `inputs/refine.md`.
- Reviewer B: completeness, ambiguity, testable AC, scope, traceability to the raw PRD or a Q-N answer.
- Reviewer C: every "existing" claim in the PRD against the scouts and the code. It also checks
  conflicts with current behavior, and roles and permissions that the code does not have.

### 5.2 `prd-stories`

The author splits the approved PRD into stories (`stories/S-N.md`), following the bundled
`story-standard.md` (the Agora story rules, adapted). Each story says `**Covers:** PRD-1, PRD-3` and
`**Repos:** frontend, backend` (informational). `prd-trace --check stories` runs, then reviewer B
reviews. The user signs off, and the stage moves to `edd`. The stories are then ready for
`/eureka:prd-publish <feature> stories`.

### 5.3 `prd-edd`

The author writes `edd.md`. Its fixed sections include per-repo Codebase Findings, a **Cross-repo
contract** (`API-N` with owner repo, consumers, auth, request and response examples, and error cases
with status + error key), data-model changes (`DM-N`), per-repo designs, a story mapping, failure
modes, per-repo blast radius, and a rollout order. Deep scouts run first, one per repo. Reviewer B
checks grounding in both repos and the blast radius. Reviewer C checks story AC coverage and contract
consistency: every endpoint the frontend design uses is defined, and fields match `DM-N`.

### 5.4 `prd-plan`

The author writes `plan/plan.md` (the step table, waves, and story → step map) and `plan/step-N.md`.
`step-0.md` is a pre-check with no code. Each step file is self-contained:

```
### Step 3: Bulk invite form

**Repo:** frontend
**Depends on:** ST-2
**Delivers:** S-1.AC-1, S-1.AC-2, S-2.AC-3
**Implements:** none
**Consumes:** API-1
**Size:** M
**Flags:** None
**Not in this step:** `src/api/invitations.ts` is also edited by ST-5 (adds retry)
**Commit message:** feat(invitations): add bulk invite form

#### Distilled Context      (AC and contract items copied verbatim)
#### Tasks
#### Files to Create / Modify   (paths relative to the step's repo)
#### Tests & Verification        (exact commands for that repo)
#### Hand-off
```

`Depends on: ST-2 (contract-only)` marks an edge that does not block. The mechanical gates
(`plan-graph --strict`, `prd-trace --check plan`) run, then reviewer B checks EDD fidelity, step size
and self-containment. A step marked `L` must be split.

### 5.5 `prd-implement`

One step per run:

```
gates: stage=implement · step ready (prd-state next) · repo on the feature branch · clean tree
  ─▶ plan-diff --mark (that repo) ─▶ IMPLEMENT (subagent; edits only the step's repo)
  ─▶ REVIEW B ∥ C on the step's diff (plan-diff --since) ─▶ TRIAGE (ledger, P0/P1/P2 score)
  ─▶ both approve ─▶ COMMIT (commit_mode) ─▶ prd-state done ─▶ STORY CHECK for newly complete stories
  ─▶ STOP: print progress + the exact next command
```

- **Commit.** `auto` commits when both reviewers approve. `ask` asks first. `off` leaves the change
  uncommitted, and the next step's marker still isolates the diffs. The commit contains exactly the
  files `plan-diff --since <marker> --name-only` lists. The message comes from the step's
  `**Commit message:**`, with the Jira key of the main delivered story when one is published. It has
  no AI attribution and no trailers. The flow never pushes.
- **Story check.** `prd-state done` prints the stories whose last delivering step just landed. For
  each one, a checker subagent writes `story_checks/S-N.md`: every AC with MET-TEST / MET-CODE /
  MANUAL / NOT-MET and evidence. The orchestrator shows the MANUAL items to the user. A NOT-MET AC
  becomes a new fix step (the user decides) or a follow-up.
- After the last step, `stage = verify`.

### 5.6 `prd-verify` and `prd-verify-fix`

Verify is the SDD 4-phase deliberation (independent → cross-read → merge → approve) over all repos.
The diff per repo is `base_ref...feature branch`. Two additions:

- a **contract check** in phase 1: every frontend call of an `API-N` matches the backend route,
  method, auth and payload;
- the **story checks** are known state, so verify does not report an AC that a story check already
  marked MANUAL-and-confirmed.

Verify-fix is the SDD adjudication stage. A fix becomes `plan/step-fix-N.md`, one per repo, with
dependencies. It runs through `/eureka:prd-implement <feature> ST-fix-N`.

### 5.7 `prd-publish`

```
/eureka:prd-publish <feature> prd | stories | edd [--dry-run]
```

1. `publish-sync plan --target <t>` renders the content, hashes it, and compares with
   `publish.json`. It prints `create N · update M · unchanged K`.
2. The skill shows that preview and asks the user to confirm. It never publishes without a yes.
3. It calls the Atlassian MCP tools. Jira: `createJiraIssue` / `editJiraIssue` with issue type Story
   and parent = the Epic. Confluence: `createConfluencePage` / `updateConfluencePage` under the parent
   page.
4. `publish-sync record` writes each key or page id and the hash into `publish.json`. A re-run
   updates the same issue or page, and it never creates a duplicate.

Local files stay the source of truth. Nothing is read back from Jira or Confluence.

## 6. Configuration

New keys, only for `"suite": "prd"` (they resolve through the same task → project → default cascade):

| Key | Meaning | Typical level |
|---|---|---|
| `repos` | the working set, `[{label, path, base_ref}]`, `repos[0]` is primary | project |
| `commit_mode` | `auto` / `ask` / `off` | project |
| `feature_branch` | branch name in every repo; empty = `feature/<feature>` | task |
| `jira` | `{project_key, epic_key, cloud_id}`; dicts merge per key across levels | project + task |
| `confluence` | `{space_key, parent_page_id}` | project |
| `stages` | per-stage model overrides, e.g. `{"edd": {"agent_c_cmd": "claude-opus"}}` | project or task |

`resolve-config --feature-dir <f> --stage edd --explain` shows the models for one stage and where
each value came from (`task:stages.edd`, `project`, `default`, …).

Per-repo coding standards: `build-context --repo <label>` adds
`docs/agora/context/repos/<label>/*.md` as "## Project Coding Standards — <label>". A Laravel step
then gets the Laravel rules, and a React step gets the React rules.

## 7. New and changed tools

| Tool | New/changed | Purpose |
|---|---|---|
| `bin/brief` | new | fill a brief template; fail on an unfilled or empty slot |
| `bin/ledger` | new | the finding ledger: ingest a round, print packets, detect stagnation |
| `bin/prd-trace` | new | traceability gates for stories and plan; `--matrix` prints PRD → S → ST |
| `bin/prd-state` | new | step and story progress: `status`, `next`, `start`, `done`, `story-checked` |
| `bin/publish-sync` | new | publish preview and record (hash-based create / update / unchanged; a diff for every update) |
| `bin/qledger` | new | the question ledger: `list`, `add`, `answer`, `ask-pm`, `assume`, `render-pm`, `gate` |
| `bin/contract-check` | new | EDD `API-N` vs Laravel `route:list --json` (path, method, auth) and vs frontend call sites |
| `bin/plan-graph` | changed | reads `step-N.md`: `Repo:`, `Depends on:`, cycles, waves, per-repo file keys |
| `bin/plan-diff` | changed | `--name-only` lists the changed files (for the step commit) |
| `bin/resolve-config` | changed | `suite: prd` defaults, dict merge, `stages` map, `--stage`, `--dispatch` |
| `bin/build-context` | changed | `--repo <label>` per-repo standards |

All changes to existing tools are backward compatible. The SDD and classic tests still pass.

## 8. Out of scope (first version)

- Reading Jira or Confluence back (two-way sync).
- Jira sub-tasks per step, and moving a Jira story to another status.
- Figma input. (A Figma link in the PRD is kept as a reference only.) A claude.ai artifact link
  (wireframes) IS read: `prd-init` exports it to `inputs/design/` with the `artifact-export` skill.
- Parallel implementation of steps. The DAG allows it, but one step per run is the default, and
  test databases are shared.
- Worktree isolation per step.

## 9. Prompt experiments (real models, fixture feature)

Fixture: `tests/fixtures/prd/feature/` (bulk invite; Laravel + React). A copy of its PRD got 5
planted defects: a vague AC, a missing failure AC, an endpoint in an AC, a 7-vs-14-day
contradiction, and an invented requirement.

| # | Run | Result |
|---|---|---|
| E1 | reviewer B, round 1, native Sonnet | 5/5 planted defects found; 13 findings, none false; `BLOCKERS:` tail = ledger count; receipt valid |
| E2 | reviewer B, round 1, Codex (cli) | 5/5 found, but two merged into one finding → D31 |
| E3 | author, round 2, native Sonnet, with the author packet and 3 answered questions | answered 13/13 findings in the ledger grammar; applied every answer. Exposed a packet sort bug (fixed + test) and brief bloat → D30 |
| E4 | reviewer B, round 2 delta, native Sonnet | 12/12 prior findings verdicted with evidence; 1 legitimate new blocker; gating 8 → 1 |
| E5+ | stories → EDD → plan authors chained, scored by the mechanical gates | see the report |

## 10. Research sources that shaped D24–D29

Hermes Agent (delegation, frozen memory), DeepSeek Harness, GitHub Spec Kit (`/clarify`, `/analyze`,
`contracts/`), AWS Kiro (EARS, task waves), BMAD (story sharding), Taskmaster (`next`), Anthropic
engineering posts (multi-agent research system, context engineering, long-running harnesses,
writing tools for agents), Manus context engineering (file system as memory, stable prefix,
keep errors), Cognition ("Don't build multi-agents" and its follow-up: single writer, clean-context
reviewer), and reviewer-loop studies (forced agreement drops bugs; debate adopts wrong majorities;
"find more" lowers signal-to-noise).

