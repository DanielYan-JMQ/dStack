# Capability modules and recipes (proposal)

**Date:** 2026-12-05
**Status:** proposal for discussion. Nothing is built. Reviewed by codex and fable (section 13). Section 5.14 (`record`) and the Records contract field were added later and are not reviewed yet. The same holds for the skill levels and runner (section 4.0, M7–M9). It also holds for the `requirement` small skills (section 5.1, M10–M11).
**Goal:** make the two development flows (sdd and prd) better by building them from shared modules,
using what pstack does well and what eureka already does well.

## 0. Summary in one page

**The idea.** Today each stage skill holds everything it needs: its own review loop, its own dispatch
rules, its own copies of shared rules. This proposal splits that into four layers:

| Layer | What it is | Example |
|---|---|---|
| **Principles** | one rule per file | "proof levels", "test first", "smallest change" |
| **Modules** | one capability with its own prose, scripts, data and tests | `requirement`, `codebase`, `review`, `build` |
| **Recipes** | a short ordered list of module steps, with your gates | sdd, prd, fix, investigate |
| **Entry points** | the skills you type | `/eureka:orchestrator`, `/eureka:sdd-design` |

**What you get.**

- A new workflow is a new recipe over existing modules. It reuses your experience instead of copying it.
- An improvement to one module reaches both flows at once. Today prd has better tools than sdd.
- A rule has one source file. A script copies it into the places that need it, so no copy drifts.

**What is new compared with today.**

1. **Understand the code** as a reusable step in every flow: `how`, `why`, `blast-radius`, `recall` (from pstack).
2. **Improve the request** before work starts: `sharpen`, `reframe` (from pstack).
3. **Alternatives before a design is picked**: two shapes, or several models in parallel (`architect`, `arena`).
4. **Prove by running**, separate from review: review gives opinions with proof levels; `prove` runs
   tests, drives the app, checks numbers and checks story acceptance.
5. **Durable state for long runs**: one decision log, a clean pause without a commit, a resume from files.

**What does not change.** Your sign-off gates, the question ledger, mechanical checks before model
review, one feature at a time, and nothing is committed, pushed or published without your flag, your
yes, or a setting you chose (prd's `commit_mode` when you run prd by hand).

**What to decide first** (section 12): the module list, how rules reach every agent, and the migration order.

## 1. How to read this

- Sections 2 and 3 say why: the problems today, and what pstack teaches.
- Sections 4 to 8 say what: the layers, every module, the principles, the recipes.
- Sections 9 to 12 say how: new entry points, what we leave out, the migration, the open decisions.
- Every module in section 5 uses the same template, so you can compare them.

## 2. The two flows today, and their problems

| Flow | Stages | Main artifact chain |
|---|---|---|
| **sdd** (default, one repo) | init → requirements → design → tasks → implement → verify → verify-fix | `spec.md` → `design.md` → `task-N.md` → code |
| **prd** (opt-in, PM PRD, several repos) | init → refine → stories → EDD → plan → implement (one step per run) → verify → verify-fix | `prd_final.md` + `questions.md` → `S-N.md` → `edd.md` → `step-N.md` → code |

Problems seen in the code and in past runs:

| # | Problem | Evidence |
|---|---|---|
| P1 | The same rules are pasted into many stages | 16 shared blocks, 2 to 20 copies each; `tests/test-shared-blocks.sh` exists only to keep them identical |
| P2 | sdd and prd each have their own review loop, and prd's has better tools | prd has `ledger`, scouts, `brief` slots; sdd's `receiving-review` text names "the ledger's `needs-proof` lines", but sdd never runs `ledger` |
| P3 | Understanding the ask is mixed with writing the spec | `sdd-requirements` does understand, ask, draft and review in one loop; a checkbox bug grew a 345-line spec |
| P4 | Understanding the code is not reusable across flows | `fix` phase 1 traces code, and prd has scouts; sdd design has no scout, and no flow has a `why` (history) step |
| P5 | The convergence rules are prose, enforced twice, and computed only in prd | sdd stages carry the `converging-rounds` block (13 copies); the orchestrator repeats them; only prd's `ledger` computes stagnation |
| P6 | Review and proof are mixed | a reviewer's opinion and a test run are both "findings"; only proof levels separate them |
| P7 | The routing text contradicts itself | orchestrator step 4 says "repo count is not the trigger", then "a two-line change spanning a backend and a frontend is prd" |
| P8 | Stage skills are long | 5,816 lines across the 16 sdd and prd `SKILL.md` files. **This proposal does not shorten them**: generated sections keep the full text in each `SKILL.md`. The gain is one source per rule. Only worker briefs get smaller, through one file per ability |

## 3. What pstack teaches, group by group

pstack has 59 skills: 24 one-rule principles and 35 working skills, plus 22 playbooks inside
`poteto-mode`.

| pstack group | pstack skills | eureka today | What to take |
|---|---|---|---|
| Entry and setup | `poteto-mode` (router + 22 playbooks), `poteto-help`, `setup-pstack`, `automate-me` | `orchestrator`, `setup`, `presets.json` | **The playbook shape:** a recipe is a short list that names skills. Our orchestrator should pick a recipe |
| Understand the code | `how`, `why`, `teach`, `recall`, `blast-radius` | prd scouts; `fix` phase 1 trace and plan blast radius | **A `codebase` module** with these abilities, for every flow |
| Shape the request | `in-your-own-words`, `sharpen`, `reframe` | the two-line restate (already taken) | **`sharpen` and `reframe`** as an optional ability in `requirement` |
| Design and run | `architect`, `arena`, `swarm`, `interrogate`, `figure-it-out`, `tdd`, `show-me-your-work` | design stages; `test-first` block; `plan-graph` | **Two shapes before one** (`architect`), **parallel candidates** (`arena`), **adversarial review proven by a run** (`interrogate`), **a decision log** (`show-me-your-work`) |
| Verify | `create-` / `maintain-verification-skill`, `benchmark-checklist`, formal verification, `statechart` | `drive-setup`, `drive-maintain` (already taken); verify stages | **A `prove` module** that uses the drive skill and `benchmark-checklist` |
| Writing and cleanup | `unslop`, `technical-writing`, `no-comments`, `bro`, `ketchup` | writing rules W1–W51, `doc-store check`, `comment-ratio` | **`ketchup`**: a plain catch-up of a long run and the calls waiting on you |
| Improve the skills | `reflect`, `correct` | `reflect`, `correct` (already taken) | nothing new |
| Specialist | `typescript-best-practices`, `make-bot-ui` | none | nothing |
| 24 principles | one rule per file, for example `prove-it-works`, `fix-root-causes` | shared blocks pasted into stages | **One file per principle**, as the single source |

Playbooks that map to our flows:

| pstack playbook | eureka equivalent | What we take (and where it goes) |
|---|---|---|
| Bug fix | `fix` | rule out several hypotheses before naming the cause (`codebase` trace); `why` for regression history |
| Feature | sdd | the "throughput checkpoint": what may run in parallel, as information for the plan (`plan`) |
| Investigation | investigate → `doc-compose` | already the same idea: read-only, cited answer |
| Multi-phase plan | prd plan | settle a question by prototype before asking (`design` prototype) |
| Session pickup, Pause safely | orchestrator durability | a clean pause with a resume note, but **without** pstack's `wip:` commit (`state`) |
| Autonomous run | `--autonomy auto` | a checkable exit condition stated first (`requirement` define done) |

What eureka already does better than pstack, and must keep:

- **Sign-off gates.** pstack trusts one agent with "never block on the human"; eureka stops for your
  sign-off on every planning artifact.
- **A question ledger** that lasts across days, with ask-PM (`qledger`). pstack assumes the person is in the chat.
- **Mechanical checks before model review** (`plan-graph`, `prd-trace`, `contract-check`).
- **A file bus with stable ids** and a computed gate (`ledger`), instead of judging stagnation from prose.
- **Cross-repo contracts** checked against real routes and call sites.

## 4. The four layers

```
 you ──▶ entry point ──▶ recipe ──▶ flow modules ──▶ support modules
                                         │                 │
                                         └──── principles ─┘
```

| Layer | Holds | Rule |
|---|---|---|
| Principles | `principles/<name>.md`, one rule each | a principle calls nothing |
| Flow modules | `modules/<name>/`, a capability a recipe step names | used by two or more recipes |
| Support modules | `modules/<name>/`, used by other modules, not named as recipe steps | `dispatch`, `state` (plus today's `worker`, `progress`) |
| Recipes | `recipes/<name>.md`, steps and gates | names modules and settings; holds no rule text |
| Entry points | `skills/<name>/SKILL.md` | the runner starts a recipe; a bigger skill runs one step of it (section 4.0) |

### 4.0 Levels of skills

Skills come in two working levels, with one runner above them. Every skill states its level in a
`**Level:**` line:

| Level | What it is | It may call | Talks to you? |
|---|---|---|---|
| **Small skill** | one ability of one module, with options, kept with its module (`doc-write` of `document`; `review-round` of `review`; `record` of `record`) | scripts only; it may start CLI workers through `run-model.sh`, never an Agent-tool subagent | **no** |
| **Bigger skill** | a piece of work a person asks for, built from small skills of one or more modules (`doc-compose`, `session-digest`, `clarify`, each stage skill) | small skills, of any module, and scripts | yes: dialog, questions, gates |
| **Runner** | `/eureka:orchestrator` only: puts bigger skills in order, one recipe per feature | bigger skills and scripts | only to report and to stop where a bigger skill stops |

**Skill names.** A skill of a module is named `<module>-<skill>`, so the name says where it
lives. A module may use a short name:

| Module | Short name | Examples |
|---|---|---|
| `requirement` | `req` | `req-clarify` (the only skill; the rest are scripts) |
| `codebase` | `code` | `code-answer`, `code-how`, `code-why` |
| `document` | `doc` | `doc-write`, `doc-compose` |
| `review` | `review` | `review-round` |
| `prove` | `prove` | `prove-probe` |
| `drive` | `drive` | `drive-setup`, `drive-maintain`, `drive-run` |
| `workspace` | `ws` | |
| `design`, `plan`, `build`, `decide`, `deliver`, `dispatch`, `state`, `record` | the full name | `state-pause`, `record-digest` |

The suite skills keep their suite as the first word (`sdd-design`, `prd-refine`, `fix`), because a
suite skill belongs to no single module. Existing names that break the rule (`session-digest`,
`jira-to-agora`) change when their module is rebuilt.

**A small skill never asks you anything.** It writes its questions to a file (the question ledger, or
its output file) and returns. The bigger skill that called it asks you, records the answer, and runs
the small skill again when it needs to. So every dialog and every gate lives in a bigger skill.

A small skill that needs a setup choice uses a default instead of asking: the `record` skill sets up
`~/EurekaLib` unless the request names another folder.

**A bigger skill never calls another bigger skill.** When two bigger skills need the same step, that
step becomes a small skill of the module it belongs to. Example: `session-digest` needs to write a
document, so it calls `doc-write`, not `doc-compose`; `doc-compose` is `doc-write` and `review-round`
plus its dialog, its review loop (`modules/review/loop-rules.md`) and `meta.json`. A procedure, such as
that loop, is prose in the bigger skill or a module text it follows, not another small skill (M15).

**Heavy reading runs in one subagent.** A bigger skill that reads a lot (a whole conversation, many
sources) runs its work in one subagent when it starts in a main chat, so only its short result
lands in the chat (`doc-compose`, `session-digest`). Inside a subagent or a worker it runs in place:
a subagent cannot start another one. Small skills never decide this; they run inside their caller.

`tests/test-plugin-structure.sh` checks the rule. A call is a path to another skill's `SKILL.md`
("read `skills/x/SKILL.md` and follow it"), or a line that runs, invokes or calls `/eureka:x`. Every
skill that calls another skill, or is called, needs a `**Level:**` line. A small skill calls no skill;
a bigger skill calls only small ones; the runner calls only bigger ones. A `/eureka:x` name in other
prose is a pointer for the reader.

**The runner.** `/eureka:orchestrator` does no module work of its own. It runs `clarify` on the
inputs, takes the route from each brief, and runs the recipe's bigger skills in order (`fix`,
`sdd-*`, `prd-*`, `doc-compose`). It stops where a bigger skill stops for you, and reports between
steps. A recipe step that is a small skill today is wrapped in its stage skill, so the runner still
calls only bigger skills. Until the flows are rebuilt (section 11), the stage skills keep their
current content and the orchestrator already counts as the runner. The test lists those stage
skills (and the deprecated v1 skills) by name as not yet levelled; a new skill is not on that list,
so it needs a `**Level:**` line as soon as it calls or is called.

### 4.1 The module contract

Every module states the same eight things, so recipes can be put together safely:

| Field | Meaning |
|---|---|
| **Abilities** | the named things it can do, one file each (`modules/<name>/<ability>.md`), so a step loads only what it names |
| **Inputs** | files it reads, and `brief` slots it needs |
| **Outputs** | files it writes, and receipt lines (for example `GATE: pass\|fail`, `LIMITED-UNTIL`) |
| **Records** | the record kinds it writes and reads through `record` (section 5.14), and when it writes each one |
| **Settings** | config keys read through `resolve-config`, with defaults |
| **Mechanical checks** | tools that must pass before any model reviews the output |
| **Stops** | when it hands control back: a user question, a round cap, a usage limit |
| **Tests** | the offline test that proves the contract |

### 4.2 How rules reach every agent

A skill loads one file, and a model can skip a "read this other file" line. Two kinds of agent need
the rules, and both get them by a tool, never by a "go read" line:

| Agent | Today | Proposal |
|---|---|---|
| The stage's own agent (reads `SKILL.md`) | shared blocks pasted by hand | **generated sections**: a script (`bin/assemble`) copies each named principle and module ability into the `SKILL.md`, between markers. A test fails when a generated section is out of date |
| A stage prompt file (`skills/*/prompts/*.md`, 20 hold shared blocks today, including all 20 `proof-level` copies) | shared blocks pasted by hand | generated sections, written by `bin/assemble` the same way |
| A dispatched worker (gets a brief) | `brief --prepend`, when the stage uses it | **an assembled brief**: `bin/assemble` builds the prompt prefix from the step's modules and their principles, then `brief` fills the slots. A test checks the brief contains every named principle |

A stage skill gets its recipe step the same way: `bin/assemble` writes the step from `recipes/<name>.md`
into the `SKILL.md`. A stage skill used by several recipes (for example `sdd-implement` in sdd, quick and
small) gets the step from its own suite's recipe; another recipe passes its settings when it calls the
skill. So there is one source file per rule and per recipe, and every agent still sees the full text.

## 5. The modules

| # | Module | Kind | One line | Status |
|---|---|---|---|---|
| 1 | `requirement` | flow | understand what is asked, and when it is done | parts exist |
| 2 | `codebase` | flow | understand what is true in the code and its history | parts exist |
| 3 | `document` | flow | write a doc to a standard | exists |
| 4 | `design` | flow | choose a shape, with alternatives and contracts | parts exist |
| 5 | `plan` | flow | split work into reviewable units with an order | parts exist |
| 6 | `review` | flow | every review: loop, builder check, deliberation, adversarial | parts exist |
| 7 | `build` | flow | implement one unit, test first; never commits | parts exist |
| 8 | `prove` | flow | show it works by running it | parts exist |
| 9 | `decide` | flow | decide what to do with review findings, with you | parts exist |
| 10 | `deliver` | flow | commit, push, PR, publish; only on a flag or your yes | parts exist |
| 11 | `workspace` | flow | the feature folder: scaffold, freshness gate, stage, sign-off, amend | parts exist |
| 12 | `dispatch` | support | run workers on any model, in parallel only when safe | parts exist |
| 13 | `state` | support | keep a run resumable: plan, decision log, pause, pickup, catch-up | parts exist |
| 14 | `record` | support | keep every kind of data in one local folder you own: sessions, evidence, decisions, calls | new |
| 15 | `drive` | support | start a project's real app, use it like a user, keep the proof, stop it | exists |

Status words: **exists** = already a module; **parts exist** = the logic exists today inside stage
skills, bin tools or blocks, and moves here; **new** = nothing today. `worker` and `progress` stay as they are.

`reflect` and `correct` stay as skills, outside the module layer. With modules, a `reflect` edit lands
in one module file instead of many stage copies.

### 5.1 `requirement`: understand the ask

The full design of this module is in [`requirement-module-design.md`](requirement-module-design.md).
Where the two differ, that file is newer.

**Purpose.** Turn any input into one requirement brief: what is wanted, why, what is missing, and how
we will know it is done. It never writes the spec, the fix or the answer.

**Only tasks.** A requirement means work that ends in a change, from any source: your prompt, a
ticket, a PRD, a manager's sentence. A general question ("how does X work?") is not a requirement:
`req-clarify` stops on it, and the runner sends it to `codebase` (`/eureka:code-how`,
`/eureka:code-why`) or to the investigate recipe.

**One skill and scripts.** The module is one skill, `req-clarify`, plus scripts (`req-prep`,
`second-analysis`, `qledger`, `code-facts`, `doc-check`, `route-set`, `workspace-stage`, `intake-state`).
An earlier version split the intake into six small skills and three module texts; each had one
caller, so they were folded back (discipline standard, section 1). The flow and the scripts are in
[`requirement-module-design.md`](requirement-module-design.md) sections 3 and 4. The first document
step (`sdd-requirements` or `prd-refine`) reads the brief as a file and never calls `req-clarify`.

The abilities below are what `req-clarify` does:

| Ability | What it does | From |
|---|---|---|
| intake | fetch a ticket, export an artifact, or take prose | `jira-to-agora`, `artifact-export` |
| classify | task or question; for a task, bug or feature, with the reason | orchestrator |
| restate | `Goal:` + `Smallest change:` | pstack `in-your-own-words` |
| disambiguate | "this could be problem A or B; here is the sign that tells them apart" | pstack `reframe` step 1 |
| improve the request (optional) | deeper ask, expert terms; you approve the rewrite | pstack `sharpen`, `reframe` |
| already built | ask `codebase` whether the change or fix already exists; stop and ask you if it may | `jira-to-agora`, `fix` phase 0 |
| expectation | the expected behavior, and where that expectation comes from | `fix` phase 1 |
| find gaps | the builder check: could a fresh engineer plan this without asking? | orchestrator |
| ask and record | the question protocol and the question ledger | `prd-refine`, `qledger` |
| scope and size | in and out of scope; the route (which documents: spec, PRD, design, EDD) | orchestrator; the route rule is open (D13) |
| define done | a checkable exit condition, besides "the agent says so" | pstack `sharpen`, autonomous run |
| update | new information arrives; re-run on the delta | prd amend path |

- **Inputs:** the raw input; `codebase` facts.
- **Outputs:** `outputs/requirement.md` (the brief); `outputs/questions.md` (the ledger).
- **Source of truth.** The brief is the **input** to the first document. After that, the signed-off
  `spec.md` (sdd) or `prd_final.md` (prd) is the source of truth, and later steps never read the brief.
  This avoids two copies of the requirement.
- **The question ledger.** Any step may raise a question: the author while drafting, a reviewer as a
  `[question]` finding. Authors append `open` questions; only the recipe's lead agent records answers.
  The draft pauses, `ask and record` runs, and the draft resumes. `qledger` needs two changes to serve
  every flow: a `my-call` status, and gate text that does not name the PRD.
- **Stops:** a question only you can answer; an input it cannot restate; an expectation with no source.
- **Rule:** read the code before you ask the person (principle "read the code before asking").

### 5.2 `codebase`: understand the code

**Purpose.** Answer questions about the code with cited facts. It reads and reasons; it does not run
code. It never talks to the user and never decides scope.

| Ability | What it does | From |
|---|---|---|
| map | what exists, per repo, cited | prd scouts |
| how | the runtime flow, from entry to exit | pstack `how` |
| why | the history: the commits, PRs and tickets that shaped the code | pstack `why` |
| trace | from a symptom to a `file:line`, ruling out several hypotheses | `fix` phase 1; pstack bug-fix |
| blast-radius | what a change breaks elsewhere, and the one fact it is safe because of | pstack `blast-radius`; `fix` phase 3 |
| recall | past context: earlier features in `docs/agora/`, follow-ups, reverted fixes | pstack `recall` |

- **Inputs:** code questions (`CQ-N`) from any module.
- **Outputs:** `outputs/code_facts.md` with `CF-N` facts.
- **Proof levels for facts.** A fact is at least L2 (a real `file:line`). `codebase` goes up to L3 (it
  walks the path and shows the bad case cannot happen). When the safety fact needs L4 (a run), it hands a
  probe to `prove`, which runs it in a temporary folder and records the result against the `CF-N`.
- **Rule:** a fact below L3 cannot close a question that changes what gets built.

**How `requirement` and `codebase` talk.** One direction, through files:

```
 requirement ── code questions (CQ-N) ──▶ codebase ── probe (L4 needed) ──▶ prove
      ▲                                      │                                 │
      └──── cited facts (CF-N), with level ──┴──────── run result ─────────────┘
      │
      ▼
 questions only you can answer ──▶ you
```

A fact that changes the ask ("already built", "the ticket contradicts the code") comes back as a fact;
`requirement` decides, or asks you. Later modules (`design`, `build`, `decide`) call `codebase` directly.
A Quick recipe may skip the files and keep the facts in the brief.

### 5.3 `document`: write to a standard (exists; `stories`, `design` and `length` are additions)

Keeps what it has: doc types, standards, skeletons, writing rules W1–W51, `doc-store check`.

- **Add** the `teach` way of explaining to the guide type: start plain, build diagrams up one part at a time.
- **Abilities are the doc types:** `brief` (the requirement brief, section 5.1), `spec`, `prd`,
  `stories` (from `prd-stories`' story standard), `edd`, `design`, `guide`, `system`.
- **Small skill:** `doc-write` (writes one doc of a type to the standard; no dialog, no review;
  `mode: revise` answers a review round's findings). Reviews are the `review` module's
  `review-round` (section 5.6). `doc-compose` is the bigger skill built from them (section 4.0). Setting `length: full | short` (short = written straight from the brief,
  for quick and small work). Tasks and steps are not doc types; `plan`(split) writes them.

### 5.4 `design`: choose a shape

| Ability | What it does | From |
|---|---|---|
| ground | trace every system the change touches: calls `codebase` map, why and blast-radius | pstack `architect` |
| two shapes | sketch two shapes; pick the one where each state has one owner and callers know least | pstack `architect` |
| alternatives (optional) | several models produce candidates in isolated folders, then cross-judge against a rubric | pstack `arena` |
| contract | cross-repo items with owner and consumers (`API-N`, `DM-N`, `EV-N`, `CFG-N`) | `prd-edd` |
| prototype | settle a question an experiment can answer, instead of asking you | pstack multi-phase plan |
| short plan | for a defect: the change at `file:line`, why not the obvious other fix, the blast radius, what stays broken | `fix` phase 3 |

- **Mechanical checks:** `contract-check` (prd).
- **Writes** each choice as a row in the decision log (owned by `state`).
- **Settings:** `alternatives: off | two-shapes | arena` (default `two-shapes`; `arena` costs several model calls).

### 5.5 `plan`: split the work

| Ability | What it does | From |
|---|---|---|
| split | tasks (one repo) or steps (one repo per step, a DAG) | `sdd-tasks`, `prd-plan` |
| right-size | a unit is the smallest one worth a fresh reviewer's gate | `task-right-sizing` |
| order | dependencies; backend first unless `contract-only` | `prd-plan` |
| parallel check | what could run at the same time, what shares state | `plan-graph`; pstack throughput checkpoint |
| trace | every requirement maps to a unit | `prd-trace` |

- **Mechanical checks:** `plan-graph --strict` (both flows), `prd-trace --check plan` (prd).
- **The parallel check is information only.** It informs the reviewer and the order. Units still run
  one at a time, because test runs share one database and prd runs one step per invocation.

### 5.6 `review`: every review

**Purpose.** One review implementation for every artifact and every diff, in every flow.

Built as one small skill, `review-round` (one round, modes `once`, `start`, `collect`), with the
script `review-run` and the procedure `modules/review/loop-rules.md`. Design:
`docs/review-module-design.md`. What were modes are lenses of `review-round`, or procedures in the
bigger skills:

| Was | Now | From |
|---|---|---|
| loop | the procedure in `loop-rules.md`: `review-round`, the author's `doc-write mode: revise`, the next round, until the computed gate passes or a stop fires | prd file bus |
| builder check | `review-round lens: builder`: "could you build this without asking?" | orchestrator |
| deliberation | not built now. Verify runs lanes instead (section 5.8, M16); the ledger sends a dispute to you after 2 rounds | sdd and prd verify |
| adversarial | `review-round lens: break` (not built yet): CLI workers on write presets, each in its own isolated worktree; a finding survives only when `prove-run confirm` proves it | pstack `interrogate` |

Other lenses: `standard` (meets its standard file), `focus:<question>`, `security`.

Shared by all modes:

| Ability | What it does | From |
|---|---|---|
| mechanical first | run the step's mechanical checks; a failure goes straight back to the author, costs no model call, and counts as an attempt | `sdd-tasks`, `prd-plan` |
| gate | `ledger` computes `GATE: pass\|fail` | `ledger` |
| proof levels | every gating finding says how it was shown (L1–L5) | `proof-level` block |
| receiving review | verify a finding before acting on it | `receiving-review` block |
| converge | round cap 3, net-decrease rule, growth check, late findings to follow-ups | `converging-rounds` block; prd D26 |
| reviewer health | is a reviewer rubber-stamping or never approving? | `reviewer-stats` |

Mechanical checks by step (each tool stays in the module that owns it; `review` runs them first):

| Step | Checks | Owner |
|---|---|---|
| sdd tasks, prd plan | `plan-graph --strict` | `plan` |
| prd stories | `prd-trace --check stories` | `plan` (trace) |
| prd plan | `prd-trace --check plan` | `plan` (trace) |
| prd EDD | `contract-check` (contract shape) | `design` |
| prd final review | `contract-check` (routes and call sites) | `design` |
| prd acceptance | `prd-trace --check tests` (run by `prove` acceptance check, not by `review`) | `prove` |
| prd PRD | `qledger gate` | `requirement` |

- **The file-bus contract** (from `docs/prd-suite.md` §4), with offline tests: write-once round
  folders; the finding and verdict grammar (`[B-4] [blocker] …`, `RESOLVED|UNRESOLVED|WITHDRAWN`);
  evidence for every `DISPUTED`, `WITHDRAWN` or `REFUTED`; late findings as `late-minor`; compact
  packets for the author and the reviewer in round 2 and later.
- **Adversarial** (`break` lens, not built yet) runs as CLI workers on write presets, started by the
  small skill, each in its own git worktree cut off from shared state. A run that needs the database
  or the app goes through `prove-run confirm`, one at a time.
- **Effect for sdd:** sdd gets the computed gate, finding ids and computed stagnation that today only
  prd has. This is a format change for sdd reviews (see section 11, phase 3).

### 5.7 `build`: implement one unit

| Ability | What it does | From |
|---|---|---|
| test first | a test that fails for the predicted reason, before the change | `test-first`; pstack `tdd` |
| implement | the unit's change, the smallest the evidence justifies | implement stages |
| scope | `plan-diff` markers keep each unit's diff separate | `plan-diff` |
| evidence | the named test ran in this session and passed | `completion-evidence` |

**`build` never commits.** Committing is `deliver`'s job (section 5.10).

### 5.8 `prove`: show it works by running it

**Purpose.** Separate "a reviewer thinks" from "we ran it". `prove` produces L4 and L5 evidence.

| Ability | What it does | From |
|---|---|---|
| run tests | the full suite, read the output | completion contract |
| run a probe | a small script against the real code, in a temporary folder, for `codebase` or adversarial review | pstack `blast-radius` step 5 |
| drive the app | call `drive-run` of the `drive` module (section 5.15); keep action, result and side effects | `drive-setup`, `browser-e2e-verify` |
| check a number | before and after, sample count, what was measured | pstack `benchmark-checklist` |
| reproduce | the original report now passes on the same surface | `fix` phases 2 and 5 |
| acceptance check | every AC id appears in a test or is marked `MANUAL`; the story check when a story's last step lands | `prd-implement` story checks; `prd-trace --check tests` |

- **Runs one at a time**, never in parallel: test runs share one database.
- **Stop:** when `drive-run` returns `no-drive-skill`, it names the part it could not verify and
  points to `/eureka:drive-setup`. It never reports that part as a pass.

### 5.9 `decide`: what to do with findings

**Purpose.** After a review leaves findings, decide with you what happens to each one.

| Ability | What it does | From |
|---|---|---|
| analyze | check each finding's validity against the code, with a recommendation and confidence | verify-fix stages |
| adjudicate | fix, reject, ratify or defer per finding, with you | verify-fix stages |
| premise check | two failed fixes on one premise: test the premise before a third | `attack-the-premise` |
| compose fixes | fix tasks (sdd) or fix steps (prd) that go back to `build` | verify-fix stages |
| cap | stop composing after `verify_cycles >= 2` | verify-fix stages |
| follow-ups | deferred findings in one numbered list (`FU-N`) | `follow_ups.md` |

- **Used by:** sdd and prd after the final review; the story check in prd; `fix` when its diff review leaves findings.

### 5.10 `deliver`: commit, push, PR, publish

| Ability | What it does | From |
|---|---|---|
| commit | small commits, one concern each, no AI attribution | orchestrator step 8b; `prd-implement` |
| pr | green full suite, bare `git push`, PR to the real base | orchestrator step 8b |
| publish | Jira stories, Confluence pages, with a preview | `prd-publish`, `publish-sync` |

Every ability here is outward-facing:

- **commit** runs only when the recipe's `commit` setting allows it. The default is `off`. The prd recipe
  run by hand keeps today's `commit_mode` (default `auto`, one commit per step): you chose that setting
  (prd decision D6), and it is decision D9 below. A run by the orchestrator always forces `commit_mode`
  to `off`, also with `--pr`.
- **pr** runs only with `--pr`, or when you ask for a PR in words. It runs once per feature, at the
  end: green full suite first, then small commits, then a bare `git push`, then the PR. This is
  today's orchestrator step 8b.
- **publish** is never run inside an orchestrated recipe. The recipe prints the exact
  `/eureka:prd-publish` command and you run it, as today.

### 5.11 `workspace`: the feature folder

| Ability | What it does | From |
|---|---|---|
| scaffold | create `docs/agora/<feature>/` and write `agora.json` | `sdd-init`, `prd-init` |
| repo set | resolve and check every repo of the working set (prd) | `prd-init` |
| freshness gate | the branch is fresh against its base before work starts | init and requirements stages |
| stage and sign-off | move `agora.json.stage`; record your sign-off | every stage |
| amend | change a signed-off artifact through `amend`, with a sign-off for a scope change | `amend`, three `amend-path` blocks |

A bare `workspace` in a recipe means `workspace`(scaffold, freshness gate).

### 5.12 `dispatch` (support): run workers

| Ability | What it does | From |
|---|---|---|
| run | any preset through `run-model.sh`, with fallback on usage limits | `run-model.sh` |
| assemble | build a worker prompt from the step's modules and principles | new (`bin/assemble`) |
| brief | fill a slot template; refuse an empty slot | `brief` |
| route | native subagent or CLI, by preset | `resolve-config --dispatch` |
| fan out | N workers in parallel, each with its own output; a dropped worker is a gap, not a pass | pstack `swarm` |
| background | long calls never run in a capped foreground | `backgrounding` block |

- **Fan-out stays inside one feature**, for isolated read-only work or isolated worktrees. Features
  still run one at a time.
- `worker` rules are added to every worker, as today.

### 5.13 `state` (support): keep a run resumable

| Ability | What it does | From |
|---|---|---|
| run plan | the plan file with a `Next action` line | orchestrator step 9 |
| decision log | the one log of decisions: what, why, evidence as a pointer; other modules write rows, stored as `decision` records in `record` | pstack `show-me-your-work` |
| pause | stop at a safe boundary, write a resume note with `git status`; **no commit** | pstack pause-safely, changed |
| pickup | resume from the files; do not redo finished work | pstack session-pickup |
| catch-up | a chat reply: what changed, in plain words, and every call waiting on you | pstack `ketchup` |
| progress | the live dashboard | `progress` |

### 5.14 `record` (support): one folder that holds all the data

**Purpose.** Keep every kind of data from every session, run and feature in one local folder that you
own. Today the data is spread over many tools and formats with nothing linking them: progress events,
`history/calls.jsonl`, ledgers, `questions.md`, the amend log, `progress.json`, `dispatch-state.json`,
and evidence files in scattered paths. Decisions and full conversations are kept nowhere.

**The root folder.** `EUREKA_RECORD_ROOT` in eureka's `.env` names a local folder. That folder holds
all the data. Some records also have copies in other places (a feature folder, the progress store),
but the root is complete on its own. Data in it is kept as long as you want: nothing in eureka
deletes or compresses it on its own.

**Two dimensions.**

| Scope | Key | Examples |
|---|---|---|
| session | `session_id` | the conversation, decisions made in chat |
| task | `run_id` (from `progress`; child workers inherit `EUREKA_RUN_ID`) | steps, model calls |
| feature | the feature folder | questions, findings, evidence, amendments |
| repo | repo path | lessons, repeated mistakes (input for `correct`) |
| global | none | account use, reviewer stats, durations |

Every record carries every key it knows, so any view can filter by any scope.

| Shape | Meaning | Rule |
|---|---|---|
| state | the current value, edited in place (`progress.json`, `questions.md`) | stays where it is, owned by its module; a change also adds one record line |
| log | history, add-only | lives in the root |
| artifact | a real file (screenshot, video, test output) | the file stays in the feature folder; the record keeps a pointer and a `sha256`, and a copy when the original may be deleted |

**Layout.**

```
<EUREKA_RECORD_ROOT>/
  sessions/index.jsonl                         one line per session: id, date, profile, repo, branch, title
  sessions/<yyyy>/<mm>/<date>_<session8>_<title>.md
  events/<yyyy>/<mm>.jsonl                     all other kinds, one JSON line each
  evidence/                                    copies of evidence files
  archive/                                     what record-archive has compressed
```

**Kinds.** `session`, `step`, `call`, `decision`, `finding`, `question`, `evidence`, `fact`,
`amendment`, `lesson`. Every line is `{ts, kind, session_id, run_id, feature, repo, …fields}`. A
correction is a new line that replaces the old one; no line is edited. Evidence ids use `PRF-N`
(`EV-N` is taken by cross-repo events in section 5.4). An evidence record names the `claim` it proves,
its proof `level` (L4 or L5), its `result`, the `command` and a pointer to the `CF-N` or finding.

| Ability | What it does | Type |
|---|---|---|
| store | `record add <kind> …`: checks the fields for the kind and appends the line | script |
| query | `record query --session/--run/--feature/--kind …` | script |
| describe | `record kinds`, `record schema <kind>`, `record where`: a session that is unsure asks the tool | script |
| session capture | `record session-sync`: copies the conversation from the Claude Code transcript (below) | script, hook |
| session read | `record sessions`, `record session show`, `record search <words>` | script |
| session digest | a short summary of one session: asked, decided, changed, open, corrected | skill `/eureka:session-digest` (model) |
| archive | compress old files in the root; `--apply` needs a token from a listing of the last hour | skill you start yourself (`/eureka:record-archive`) |
| guide | when to record what, and how to find it; other skills point to it | skill `/eureka:record` and `record-as-you-go.md` |
| setup | ask for the folder, `record init --root` (writes `EUREKA_RECORD_ROOT`, creates the layout), `eureka-setup` (registers the hook), the first sweep | `/eureka:record` and `eureka-setup` |

**Session capture.** Every Claude session is copied, also sessions that use no eureka skill. Only
the conversation is kept:

| Keep | Drop |
|---|---|
| your messages (`type: user` with `origin.kind: "human"`) | thinking blocks |
| slash commands you ran, as one line | tool calls and tool output |
| every `text` block of the AI replies, also the text between tool calls | subagent work (in separate transcript files) |
| | task notifications, messages from other sessions, system reminders, compaction summaries |
| | headless children (`claude -p`, `claude-dispatch`) by default; `--include-headless` keeps them |

- **Triggers.** A `Stop` hook after each turn, which starts the copy in the background and exits at
  once. A `SessionEnd` hook for the last turn. A sweep of every transcript at `SessionStart`, for any
  session a hook missed (about 0.05 s when nothing is new), so no cron or launchd job is needed.
  Setup runs the sweep once over the transcripts still on disk.
- **Cost.** Measured 2026-12-05 on a 28 MB transcript: 0.09 s from the start, 0.02 s for the new part
  only. The copy is about 1.5% of the raw size (420 KB of conversation in 27 MB).
- **Why copy at all.** Claude Code deletes transcripts after `cleanupPeriodDays` (30 by default).
- **Why not `last_assistant_message`.** That `Stop` hook field holds only the last text block of a turn.
- **Idempotent and crash-safe.** Each message has a `uuid`; every run skips the ids already in the
  session file, and new text is fsynced before the offset is saved.
- **Secrets.** The copy runs the same secret check as `doc-store write`; a match becomes `[redacted]`.
  The root is local, mode 700 (files 600), never published, and must stay out of sync tools.
- **Built.** `modules/record/` on branch `feature/record`; the module doc is
  `modules/record/README.md`. The context keys also include `worktree` (and `repo` is the main repo).

**How a session knows what to record.** Three ways, the most reliable first:

1. Automatic, with no model choice: hooks and scripts write sessions, steps, calls, and the evidence
   that `prove`'s own scripts produce.
2. Inside a module ability: each ability file ends with the exact `record add` command for what it
   decides. `bin/assemble` copies it into every `SKILL.md` and brief that uses the ability.
3. Sessions with no skill: one principle file, `principles/record-as-you-go.md` (kind, when, command),
   one line in `CLAUDE.md` that points to it, and `record kinds` / `record schema`.

**What each module records** (the Records field of the contract):

| Module | Writes | Reads |
|---|---|---|
| `prove` | `evidence` | |
| `codebase` | `fact` (`CF-N` with its level) | `evidence` |
| `design` | `decision` | `fact` |
| `review` | `finding` (one line per round, from `ledger`) | `evidence`, `fact` |
| `decide` | `decision` (per finding) | `finding`, `evidence` |
| `requirement` | `question` (raised, answered) | |
| `workspace` | `amendment` | |
| `dispatch` | `call` | |
| `state` | `decision` rows, pause notes | everything, for catch-up and pickup |
| `progress` (as today) | `step` | |
| a future `qa` | | `evidence` by story and AC id |

- **Inputs:** transcripts under `~/.claude*/projects/`; `record add` calls.
- **Outputs:** files under the root only. It never writes into a repo.
- **Settings:** `EUREKA_RECORD_ROOT` (required; with none, `record add` exits 0 and writes nothing, so
  work never stops for it), `EUREKA_RECORD_INCLUDE_HEADLESS=1` (default off), `EUREKA_RECORD=0`.
- **Stops:** none. A failed write prints one line to stderr and never blocks the session.
- **Tests:** `tests/test-record.sh`, offline: the kind schemas, the keep and drop table, idempotent and
  crash-safe session sync, parallel syncs, archive with a stop midway, redaction, modes.

### 5.15 `drive` (support): start the real app and use it

**Purpose.** Many steps need the real app running: verify, qa, reproduce, a demo, a screenshot.
`drive` gives them one way to start it, use it like a user, keep the proof and stop it. Each
project has its own drive skill (`.claude/skills/drive-<app>/`) that holds the how; the module
holds the rules and the skills around it. Details: `modules/drive/README.md`.

| Skill | Level | What it does |
|---|---|---|
| `drive-setup` | bigger | writes the project's drive skill and feature map, proves it once (from pstack `create-verification-skill`) |
| `drive-maintain` | bigger | checks the drive skill against the app: source wave, then a live pass (from pstack `maintain-verification-skill`) |
| `drive-run` | small | runs the drive skill for a caller: modes `once`, `up`, `drive`, `down`; returns `pass`, `fail`, `blocked` or `no-drive-skill` |

- **Inputs:** the repo and its drive skill; `drive-run` takes `mode`, `journey`, `expect`,
  `instance`, `out`, `claim`, `refs`.
- **Outputs:** the drive skill (uncommitted); per run an evidence folder outside the repo and
  `drive-instance.json`; the `DRIVE:` block.
- **Records:** one `evidence` record (`L5`) per driven journey, pass or fail.
- **Settings:** none of its own; the drive skill names its ports and evidence root.
- **Mechanical checks:** Doctor before the first drive and after a failed one; the evidence still
  exists after cleanup.
- **Stops:** no drive skill, no outbound guard, a failed Doctor, an instance already up that this
  run did not start.
- **Tests:** `tests/test-plugin-structure.sh` (the skills and their levels). A live drive needs a
  real project, so `drive-setup` step 4 and `drive-maintain`'s live pass prove it.

`prove` (section 5.8) calls `drive-run` for "drive the app"; `drive` itself judges only the journey
it drove. `fix` and `progress-verify` still describe driving in their own words; they move to
`drive-run` when they are rebuilt (section 11).

## 6. The principles

One file per rule in `principles/`, the single source. `bin/assemble` copies it into every `SKILL.md`
and brief that names it.

| Principle | Today | Used by |
|---|---|---|
| proof levels | `proof-level` block, 20 copies | `review`, `codebase`, `decide` |
| receiving review | block, 12 copies | `review`, `decide` |
| root cause first | block, 6 copies | `requirement` (bugs), `codebase` trace, `build` |
| test first | block, 3 copies | `build`, `prove` |
| completion evidence | block, 5 copies | `build`, `prove` |
| attack the premise | block, 3 copies | `decide` |
| right-size the unit | block, 2 copies | `plan` |
| smallest change | restate rule | `requirement`, `build` |
| read the code before asking | new | `requirement` |
| prototype before asking | new, from pstack | `design`, `requirement` |

The other 9 shared blocks are module text, not principles. They move into modules:

| Block | Copies | Moves to |
|---|---|---|
| `dispatch-fallback`, `backgrounding` | 15 each | `dispatch` |
| `reviewer-stats`, `converging-rounds`, `review-brief-slots` | 13, 13, 4 | `review` |
| `amend-path`, `amend-path-sdd`, `amend-path-prd` | 4, 5, 7 | `workspace` |
| `file-bus-prd` | 5 | `review` |

## 7. How to read a recipe

| Sign | Meaning |
|---|---|
| `A → B` | B starts after A finishes |
| `A ⟲ B` | A and B loop together until B passes (for example `document ⟲ review`) |
| `each(unit): …` | repeat for every task or step, one at a time |
| `[gate: …]` | stop for you |
| `↩ N` | go back to step N |
| `module(abilities; settings)` | which abilities run, and with which settings |

**Rules for every recipe:**

- No recipe drops the review of a code diff. Sizing shrinks planning, never code review.
- A question raised in any step goes to `requirement`(ask and record), then the step resumes.
- Mechanical checks run before any model review (section 5.6).
- A step that must change a signed-off artifact runs `workspace`(amend), with your sign-off for a scope change.
- A recipe that changes code ends with `deliver`(commit, pr), which runs only with `--pr` or when you ask for a PR in words.

## 8. Recipes: the two flows rebuilt

### 8.1 sdd recipe

| # | Step | Gate |
|---|---|---|
| 0 | `workspace`(scaffold, freshness gate) | |
| 1 | `requirement`(intake, classify, restate, already built) → `codebase`(map) → `requirement`(find gaps, ask and record, scope and size, define done) | questions only you can answer |
| 2 | `document`(spec) ⟲ `review`(loop; builder check for Small) | **[gate: sign-off spec]** |
| 3 | `design`(ground, two shapes) → `document`(design) ⟲ `review`(loop) | **[gate: sign-off design]** |
| 4 | `plan`(split, right-size, parallel check) ⟲ `review`(loop) | **[gate: sign-off tasks]** |
| 5 | each(task): `build` ⟲ `review`(loop on the diff) | |
| 6 | `prove`(run tests, drive the app) | |
| 7 | `review`(deliberation) → `decide` → ↩ 5 for fix tasks, at most 2 cycles | **[gate: your decision per finding]** |
| 8 | `deliver`(commit, pr), only with `--pr` | |

**What sdd gains:** a separate understand step (P3), code facts before questions (P4), the question
ledger, the computed gate and computed stagnation (P2, P5), alternatives in design, and proof by
running (P6).

### 8.2 prd recipe

| # | Step | Gate |
|---|---|---|
| 0 | `workspace`(scaffold, repo set, freshness gate) | |
| 1 | `requirement`(intake, classify, restate, already built) → `codebase`(map per repo, why) → `requirement`(disambiguate, expectation, find gaps, ask and record with ask-PM, scope and size, define done) | questions only you or the PM can answer |
| 2 | `document`(prd) ⟲ `review`(loop) | **[gate: sign-off PRD]**; prints the publish command |
| 3 | `document`(stories) ⟲ `review`(loop; checks: `prd-trace --check stories`) | **[gate: sign-off stories]**; prints the publish command |
| 4 | `design`(ground, two shapes, contract) → `document`(edd) ⟲ `review`(loop) | **[gate: sign-off EDD]**; prints the publish command |
| 5 | `plan`(split as steps, order, parallel check, trace) ⟲ `review`(loop) | **[gate: sign-off plan]** |
| 6 | each(step, one per run): `build` ⟲ `review`(loop on the diff) → `deliver`(commit; `commit_mode`) → `prove`(acceptance check when a story's last step lands) → `decide` if the story check fails | your decision on a failed story check |
| 7 | `prove`(run tests, acceptance check) → `review`(deliberation; checks: `contract-check`) → `decide` → ↩ 6 for fix steps, at most 2 cycles | **[gate: your decision per finding]** |
| 8 | `deliver`(commit, pr), only with `--pr` | |

`design` writes each choice to the decision log in step 4.

**What prd gains:** `why` and `blast-radius` in design, alternatives before the EDD is fixed, a
separate prove step, and the decision log. Its own tools (ledger, scouts, contract) move into modules
that sdd also uses.

### 8.3 Other recipes, for comparison

| Recipe | Steps | Gates |
|---|---|---|
| fix | `workspace`(scaffold, freshness gate) → `requirement`(classify, restate, already built, expectation) → `codebase`(trace, why, blast-radius) → `prove`(reproduce) → `design`(short plan) → `review`(builder check) → `build` ⟲ `review`(loop on the diff) → `prove`(reproduce, run tests, drive the app) → `deliver`(commit, pr; only with `--pr`) | **[gate: agree the fix plan]** before `build`; stop when the test does not fail as predicted |
| investigate | `req-clarify` marks the input as a question → `codebase`(how, why) → `document`(guide) | none. A question is not a requirement, so no brief and no `clarify`. No feature workspace: `document` writes to the doc-compose store, as today |
| quick feature | `workspace` → `requirement`(restate, already built) → `codebase`(map) → `document`(spec, design; length: short) → `plan`(split; one task) → `review`(builder check) → `build` ⟲ `review`(loop on the diff) → `prove`(run tests) → `review`(deliberation) → `decide` → `deliver`(only with `--pr`) | **[gate: sign-off spec, design and task]**, the three shown together in one message (today they are separate gates; a decision for you, D11); your decision per finding |
| small feature | `workspace` → `requirement`(restate, already built) → `codebase`(map) → `requirement`(find gaps) → `document`(spec; length: short) ⟲ `review`(builder check) → `document`(design; length: short) → `plan`(split) → `build` ⟲ `review`(loop on the diff) → `prove`(run tests) → `review`(deliberation) → `decide` → `deliver`(only with `--pr`) | **[gate: sign-off spec]**, **[gate: sign-off design]**, **[gate: sign-off tasks]**; your decision per finding |

### 8.4 How the orchestrator changes

- **The orchestrator is the runner** (section 4.0). It calls only bigger skills and scripts.
- **Routing needs the brief first.** The runner runs `clarify` on the inputs. Each brief carries its
  kind and its route, and the runner picks one recipe per feature from them. In the recipes above,
  the `requirement` steps run inside `clarify`, before the recipe's other steps. Grouping several
  inputs stays open (D10).
- **The routing rule is stated once:** a defect goes to fix; a question goes to investigate; prd only
  when you ask for it; everything else sdd. Repo count does not choose prd. This fixes P7.
- **Sizing** (Quick, Small, Project) becomes module settings, for example the builder check for Small.
- **Convergence rules live only in `review`**, so a stage run by hand gets the same computed rules (P5).
- **Unchanged:** one feature at a time; sign-off gates at every autonomy level; an orchestrated run
  forces `commit_mode` off and commits only in `deliver`(pr) with `--pr`; it never publishes.

## 9. New entry points (skills you can type)

| Skill | Runs | Difference from what exists |
|---|---|---|
| `/eureka:req-clarify` | the bigger skill of `requirement` (section 5.1) | shapes a task from any source before deciding anything; writes the brief and the ledger only, and proposes the route |
| `/eureka:code-how`, `/eureka:code-why` | `codebase` how or why | answers in chat and keeps nothing; investigate writes a stored guide |
| `/eureka:code-blast-radius` | `codebase` blast-radius (+ `prove` probe) | checks a small diff you do not trust yet |
| `/eureka:state-catch-up` | `state` catch-up | after a long run: what changed and what waits on you, in chat |
| `/eureka:state-pause`, `/eureka:state-pickup` | `state` pause or pickup | stop cleanly without a commit, and resume from files in a new session |
| `/eureka:record-archive` | `record` archive | only you start it: compress old session files and events in the record root |

The existing stage skills (`/eureka:sdd-design` and others) stay as entry points that run one recipe step.

## 10. What we leave out

| pstack part | Why not |
|---|---|
| Cursor-only steps: Bugbot, Cursor Automations, cloud `swarm` workers | not available in Claude Code |
| formal verification, `statechart` | no current use in our repos |
| `typescript-best-practices`, `make-bot-ui` | specialist; not part of the flows |
| `no-comments` (Comment Sicko) | `comment-ratio` already gives the signal |
| `ketchup-video` | the text catch-up is enough |
| "never block on the human" | conflicts with our sign-off gates; we keep the gates |
| the `wip:` commit in pause-safely | eureka never commits without a flag |

## 11. Migration

One step at a time. Every phase keeps the offline suite green and lists the tests it changes. Old
stage skills keep working until their recipe step replaces them. The deprecated v1 skills are frozen:
their text does not change by hand, but `bin/assemble` writes their generated sections too, so
`test-shared-blocks.sh` (which compares every `skills/*/SKILL.md` and `skills/*/prompts/*.md`) stays green.

| Phase | Work | Tests that change |
|---|---|---|
| 1 | `principles/` as the single source for the 7 principle blocks; `bin/assemble` writes them back into every `SKILL.md` and `prompts/*.md` file that holds them, between markers. Text in skills does not change | new: the generated sections match their source. `test-shared-blocks.sh` and `test-prompt-contract.sh` stay as they are |
| 1b | `record` module: root folder, `record add` / `query`, session capture hooks and sweep, setup step. It has no dependencies, so it lands early; `prove`, `state` and the decision log use it from their own phases | new: record contract tests |
| 2 | `dispatch` module: the dispatch and backgrounding blocks; `assemble` builds worker briefs | new: an assembled brief contains every named principle |
| 3 | `review` module; prove it on `sdd-requirements` and `prd-refine`. sdd reviews move to finding ids and the round-folder layout | `test-prompt-contract.sh` for the two stages; new `review` contract tests. **Cutover:** the new format applies only to a stage that starts after the change; a stage in the middle keeps the old one |
| 4 | `requirement` + `codebase` modules; `qledger` gets `my-call`; `/eureka:req-clarify`, `/eureka:code-how` | new module tests; `test-qledger.sh` |
| 5 | `workspace`, `state`, then `design`, `plan`, `build`, `prove`, `decide`, `deliver` | per module; `test-shared-blocks.sh` is removed when no stage pastes a block |
| 6 | recipes; the orchestrator picks recipes | orchestration contract tests |

## 12. Open decisions for you

| # | Decision | Options | My lean |
|---|---|---|---|
| D1 | Is the module list right (11 flow + 3 support)? | merge some, split some | as listed |
| D2 | Module contract fields | the eight in section 4.1 | as listed |
| D3 | How rules reach every agent | generated sections + assembled briefs / read by reference | generated + assembled |
| D4 | Where recipes live | `recipes/` folder / inside the orchestrator | `recipes/` folder |
| D5 | Link between `requirement` and `codebase` | files with ids (`CQ-N`, `CF-N`) / facts inside the brief | files; Quick may keep facts in the brief |
| D6 | Approve the rewritten request? | always / only when "improve the request" ran / never | only when it ran |
| D7 | `alternatives` default in `design` | off / two-shapes / arena | two-shapes; arena on request |
| D8 | Should `qledger` replace sdd's prose Open Questions? | yes, with `my-call` added / no | yes |
| D9 | prd commits when run by hand | keep `commit_mode` default `auto` / change to `off` | keep `auto`, as today |
| D10 | Grouping several inputs | `clarify` / the runner | parked, as agreed |
| D11 | Quick feature sign-offs | three separate gates, as today / three shown in one message | one message, three explicit yeses |
| D12 | Name used for the AI in session files | Claude / AI | Claude (the files are only for you) |
| D13 | How the route picks the documents (spec, PRD, design, EDD) | by size alone / by two questions: who owns the "what" (spec or PRD), and how much of the "how" needs its own review (none, design section, design, EDD) | two questions; under discussion |

## 13. Review log

**Round 1** (codex: 18 findings, 15 blockers; fable: 30 findings, 5 blockers). All accepted. Main changes:

| Finding | Change |
|---|---|
| routing needs classification before a recipe exists (codex R-1) | preflight `requirement`(intake, classify, restate) in §8.4 |
| no init, freshness gate or amend (codex R-2, fable R-10, R-11) | new module `workspace`; step 0 in recipes |
| rules can still be skipped; phase 1 breaks tests (codex R-3, R-4; fable R-2, R-17, R-18) | §4.2 generated sections + assembled briefs; phase 1 keeps text in place; 7 principle blocks vs 9 module blocks |
| `codebase` read-only vs blast-radius runs code (both) | `codebase` up to L3; L4 probes go to `prove` |
| fix recipe lost the plan agreement (both) | Gate column in every recipe |
| mechanical checks had no owner (both) | contract field + `review` "mechanical first" rule |
| story check outside modules (codex R-8) | `prove` acceptance check |
| `build` could commit in sdd and in orchestrated prd (both) | `build` never commits; `deliver` commit with default `off` |
| publish inside an orchestrated recipe (fable R-4) | the recipe prints the command; you run it |
| `review` and `verify` both reviewed (both) | deliberation and adversarial are `review` modes; `verify` became `decide` |
| `ledger` needs a full file-bus contract (codex R-11; fable R-15) | contract listed in §5.6; sdd cutover rule in §11 |
| P2, P4, P5 were wrong (codex R-13, R-14; fable R-1, R-28) | rewritten from the code |
| prd recipe did not run `why` or the decision log (codex R-15, R-16; fable R-8) | `design` ground calls why; `state` owns the log |
| recipe signs undefined (both) | §7 |
| small feature had no diff review (fable R-5) | added, plus a rule for every recipe |
| other suggestions (fable R-12, R-13, R-14, R-16, R-19, R-21 to R-27, R-29; codex R-12, R-17) | applied in the sections they name |

**Round 2** (codex: 17 of 18 resolved, 2 new blockers; fable: all 30 resolved, approved). All accepted:

| Finding | Change |
|---|---|
| stories ran `plan`(trace) instead of the stories check, with no author in the loop (codex R-7) | "Mechanical checks by step" table in §5.6; prd step 3 is `document`(stories) ⟲ `review`(checks: `prd-trace --check stories`); `plan-graph --strict` in both flows |
| `requirement` asked questions before `codebase` ran (codex R2-1) | step 1 split: `requirement` → `codebase` → `requirement`(find gaps, ask) |
| recipes named abilities no module declares (codex R2-2) | added `requirement`(already built) and `design`(short plan); `prove` steps use declared names; investigate needs no workspace |
| `--pr` on orchestrated prd would commit each step before the full suite (fable) | orchestrated runs always force `commit_mode` off; `deliver`(commit, pr) runs once at the end of every code recipe |
| `workspace` named in recipes but called support (codex) | `workspace` is a flow module |
| v1 copies would fail `test-shared-blocks.sh` (fable) | `bin/assemble` writes v1 generated sections too |
| P8 not solved (fable) | P8 now says so |
| no Quick recipe; amend not shown; recipe step loading (fable) | quick feature recipe; amend rule in §7; §4.2 covers recipe steps |

**Round 3** (codex: 1 open item; fable: approved, 8 late observations). All accepted: `workspace`
declares `repo set` and a default for a bare `workspace`; `bin/assemble` also writes prompt files;
one wording for `--pr`; small feature writes a compact design and tasks; quick feature gets a builder
check and decision D11; recipes use `plan`(split) for tasks and `document`(…; length: short); one owner for `prd-trace --check tests`; §4.2 says which recipe step a shared
stage skill gets.

**Final check** (codex round 5 and fable: both APPROVED, 0 blockers). Fable's four late observations
applied without another round: small feature keeps all three sign-offs; the prompt-file count is 20;
§11 names prompt files; §5.3 marks `stories`, `design` and `length` as additions.

## 14. Decisions log

| # | Decision | Reason | Decided by |
|---|---|---|---|
| M1 | Modules are capabilities, not stages | shared logic needs one home; a module per stage would still copy it | Daniel, 2026-12-05 |
| M2 | Understanding the ask (`requirement`) and understanding the code (`codebase`) are two modules | pstack's "understand" means the code; the request is a different job with a different source of truth | Daniel, 2026-12-05 |
| M3 | A `record` support module keeps all data in one local folder (`EUREKA_RECORD_ROOT`); copies elsewhere are allowed, the root is complete | one place for everything; kept as long as you want | Daniel, 2026-12-05 |
| M4 | The module contract gets an 8th field, Records | each module states what it records | Daniel, 2026-12-05 |
| M5 | Records have a session scope, and every session is captured, also outside eureka: your messages and the AI's visible replies only | conversations hold decisions that belong to no flow | Daniel, 2026-12-05 |
| M6 | Capture runs from a background `Stop` hook plus a sweep at `SessionStart`; archiving or compressing is a skill only you start | the hook costs about 0.02 s a turn; nothing old is changed without you | Daniel, 2026-12-05 |
| M7 | Two levels of skills: bigger skills call small skills; small skills call only scripts; a bigger skill never calls another bigger skill (section 4.0) | no dialog inside a dialog or subagent inside a subagent; a shared step has one home in its module | Daniel, 2026-12-05 |
| M8 | The orchestrator is a runner above the two levels: it calls only bigger skills and scripts, and does no module work | keeps the stage skills you type today; the rule in M7 holds everywhere else | Daniel, 2026-12-05 |
| M9 | A small skill never asks you anything; it returns questions as data, and the bigger skill asks | every dialog and gate lives in a bigger skill | Daniel, 2026-12-05 |
| M10 | The requirement brief is a `document` type (`doc-write`, type `brief`; reviewed by `review-round` against the brief standard); `requirement` has no writer of its own | one writer and one standard for every doc | Daniel, 2026-12-05 |
| M11 | A requirement is always a task (work that ends in a change), from any source; a general question goes to `codebase` or investigate | the brief and its route only make sense for work | Daniel, 2026-12-05 |
| M12 | A skill of a module is named `<module>-<skill>`, with a short module name where one exists (`req`, `code`, `doc`, `ws`) | the name says which module holds the skill | Daniel, 2026-12-05 |
| M13 | A bigger skill that reads a lot runs its work in one subagent when it starts in a main chat; in a subagent or worker it runs in place | the reading never lands in the chat that asked for it | Daniel, 2026-12-05 |
| M14 | Starting and driving the real app is its own support module, `drive` (`drive-setup`, `drive-maintain`, small `drive-run`); `prove` and other steps call `drive-run` | verify, qa, reproduce and demo steps all need the app up, so one small skill serves them all | Daniel, 2026-12-05 |
| M15 | A small skill is one capability with options (`review-round` lenses and modes, `prove-run` kinds, `drive-run` modes); a procedure is prose in the bigger skill, or a module text it follows (`loop-rules.md`) | small skills stay reusable; a procedure is "small skill, some prompt, another small skill", not a chain of small skills | Daniel, 2026-12-06 |
| M16 | Verify runs lanes (tests, live journeys, a diff audit), not a deliberation | a lane with no result is a gap, never a pass; the ledger already sends disputes to you | Daniel, 2026-12-06 |
