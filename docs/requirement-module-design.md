# The `requirement` module: design

**Date:** 2026-12-05, rewritten 2026-12-07.
**Status:** one skill, `req-clarify`, plus scripts, on branch `feature/req-quality`. It details section
5.1 of [`modules-design.md`](modules-design.md) and follows `modules/discipline/standard.md`. Ids such
as M7, D8 and D10 are decisions and open points in `modules-design.md`. The review rounds of the first
design are in section 13 as history.
**Goal:** turn any request for work into one brief in one format, with the user's decisions and a
route that says which documents the work needs.

## 0. Summary

- A requirement is always a **task**: work that ends in a change. A request only to explain something
  goes to `doc-compose`.
- One **input** (one request, with all its sources) becomes one **brief** in a fixed format (section
  5), plus the question ledger and a route.
- The module is **one skill and scripts**. `req-clarify` runs as a thin session (it asks the user and
  shows the result) and one long-lasting worker subagent (it reads, writes and decides what to ask).
  Scripts own state and every check that can fail mechanically.
- **The size comes first** (section 4.1), from `--tier`, from the user's words, or from one question,
  before any code is read.
- **One second reading on another model** runs in parallel for Standard and Large (section 4.2).
- **Facts are looked up; decisions are asked** (section 7), in rounds, each with a recommendation.
- The route answers two questions (section 8): who owns the "what" (spec or PRD), and how much of the
  "how" needs its own review (short design, full design, EDD).
- `fix`, `sdd-requirements` and `prd-refine` read the folder that `req-clarify` leaves. They do not
  run the intake themselves.

## 1. Words used here

| Word | Meaning |
|---|---|
| input | one request for work: a prompt, a ticket, a PRD. It may have several sources |
| source | one item of an input, stored word for word in `inputs/` |
| brief | `outputs/requirement.md`: the input in the fixed format (section 5) |
| what doc | the document that says what to build and why: `spec` or `prd` |
| how doc | the document that says how to build it: `design` (short or full) or `edd` |
| surface | one place a user or another system touches: a screen, an endpoint, a command, a table |
| tier | a named route: Quick, Small, Standard, Standard + EDD, Large, Bug (section 8.3) |
| size | the tier the user chose before any code was read; the route never goes below it |
| ledger | `outputs/questions.md`, the question list that `qledger` reads and writes |
| `Q-N` | one question in the ledger |
| `CF-N` | one cited fact about the code, in `outputs/code_facts.md` |
| proof level | how strong a fact is: L2 a real `file:line`, L3 the path read through, L4 a run |

## 2. Rules this design follows

| # | Rule | From |
|---|---|---|
| R1 | A skill controls the flow and the output format. It does not tell the model how to read, think or judge | section 4.3; `modules/discipline/standard.md` |
| R2 | A step used by one workflow stays in that workflow or becomes a script, never a small skill | discipline standard, section 1 |
| R3 | A mistake that can fail mechanically fails in a script, not in more skill text | discipline standard, layer 3 |
| R4 | Facts are found by the agent; only decisions go to the user | Matt Pocock's `grilling` |
| R5 | A decision that changes what gets built is never assumed | this design |
| R6 | The runner (orchestrator) calls only bigger skills and scripts | M8 |
| R7 | One source of truth at a time: the brief until the first signed document; after that, that document | section 5 |
| R8 | Every sign-off gate stays at every autonomy level | proposal section 8.4 |

## 3. The pieces

### 3.1 The skill

Profile Balanced, as a **thin session with one long-lasting worker** (`docs/session-worker-pattern.md`):

| File | Who follows it | Does |
|---|---|---|
| `skills/req-clarify/SKILL.md` (about 45 lines) | the user's session | starts the worker, asks the user each round, sends the answers to the same worker (SendMessage), shows the report. It reads no code |
| `skills/req-clarify/worker.md` | one subagent, for the whole task | every step below: stage, size, open, read, compare, decisions, brief, route, done. It writes round files and returns; it never talks to the user |

Inputs: a Jira key or URL, an Azure DevOps URL, a
file or prose; `--staged <dir>` (the orchestrator staged it); `--feature-dir <folder>` (resume);
`--reroute <folder> --reason`; `--tier <size>`. It never writes the spec, the fix or code.

### 3.2 Scripts (no judgment)

| Script | Does |
|---|---|
| `req-prep stage` | Makes `docs/agora/.staging/<stamp>/` and stores the source through `source-fetch` (Jira, file, prose, Azure DevOps with pasted text). Prints `STAGED` and `SOURCE` lines |
| `req-prep open` | Runs `workspace-scaffold` (freshness gate, neutral folder, sources moved in), records the size (`intake-state size-set`) and the repos (`repo-set`), writes the `code_facts.md` header, starts `second-analysis` for Standard and Large, marks step 5, and prints the exact commands for the later steps. Refuses kind bug with a size other than Bug, and `--size-by` other than `user`, `tier` or `kind` |
| `req-prep commands` | Prints those commands again, for a resumed run |
| `source-fetch` | Stores one source word for word, with an origin line |
| `workspace-scaffold` | The folder: exit 10 when it exists for other work, 11 when the branch is 30 or more commits behind; resumes a folder of the same key |
| `repo-set` | Checks and records one repo of the working set |
| `second-analysis` | Runs one read-only model in the background (default `codex`, with a fallback on a usage limit), waits for it, and checks its sections (section 4.2) |
| `code-facts` | Gives the next `CF-N` number and checks every fact line (section 7.1) |
| `qledger` | The question ledger: `add`, `answer`, `assume`, `ask-pm`, `gate` |
| `doc-check --type brief` | Checks the brief's sections, in order, and the skeleton's label lines (`Risks:`, `In:`, `Out:`, `Files:`) |
| `doc-store check` | Refuses a secret or an attribution in the brief |
| `route-signals` | Counts repos and cross-repo contracts from the typed facts |
| `route-set` | Writes the confirmed route into `agora.json`; refuses a route not in section 8.3, and an agent as confirmer when no proposal exists |
| `workspace-stage` | Adds the files of the route (spec and design, PRD and EDD, or `fix.md`) |
| `intake-state` | The step marker (5, 11, 15) and the size. `done 15` refuses (exit 4) while the brief fails `doc-check` or `qledger gate` fails |

## 4. The flow

```
 1  req-prep stage             the source → staging            (skip with --staged)
 2  fast exit                  only an explanation wanted → print the doc-compose command, stop
 3  size                       --tier, the user's words, or one question (section 4.1)
 4  req-prep open              folder, size, repos, facts header, second reading, commands  → step 5
 5  read the code              as the engineer who must build it; CF-N facts; code-facts check
 6  compare                    Standard and Large: second-analysis wait, check its claims in the code
 7  ask                        decisions in rounds, recommendation first; qledger records them  → step 11
 8  brief                      from the skeleton; doc-check and doc-store check pass
 9  route                      the size is the floor; ask before going above it; route-set, workspace-stage
10  done                       Status ready; intake-state done 15 (refuses on a bad brief or an open blocking question)  → step 15
```

Steps 3 and 7 are where the worker returns to the session: it writes a round file of at most 4
questions and ends with a `STATUS:` block. The session asks the user and sends the answers back to
the same worker, which goes on with its context intact.

The report names the folder, the kind, the size and route with who chose them, the brief's counts,
the second reading's result, and one next command (`/eureka:fix`, `/eureka:prd-refine` or
`/eureka:sdd-requirements`). When a blocking question waits for the PM, the brief stays `draft`, the
report says `status stopped`, and the next step is to record the PM's answers and resume.

**Resume.** `intake-state get` gives the last step done. `req-prep commands` prints the commands. The
ledger keeps every answer, so nothing is asked twice.

### 4.1 Size first

The size is known before any code is read, in this order:

1. `--tier`, passed by the orchestrator after its size dialog (one question per feature, at most 4 per
   call).
2. Size words the user wrote in the chat. Words inside a ticket or a file are evidence, not the user
   naming a size.
3. Otherwise one question, at every autonomy level, with a recommendation from the text.

| Size | When the text shows | What changes |
|---|---|---|
| Quick | one small, exact change that names its place | no second reading; at most one question round; a brief of at most 40 lines |
| Small | one behavior in one area, no data or contract change | no second reading |
| Standard | several behaviors, data or schema, an API, a refactor, or too short to judge | second reading |
| Large | a PRD, a PM ticket with product decisions, an Epic, several teams or repos | second reading; route Large |
| Bug | broken behavior with an expected result | reproduction-first brief; route Bug |

A text too short to judge is Standard, never Quick. `intake-state size-set` records who chose the
size and refuses an agent. The route can grow above the size only on the user's yes; it never
shrinks by itself.

### 4.2 Second reading

For Standard and Large, `req-prep open` starts `second-analysis`: one read-only model, by default
`codex`, so it does not share the lead's blind spots. It gets the staged sources and the repo paths,
never the lead's notes. It writes `outputs/second/analysis.md` in fixed sections: goal, meanings,
smallest change, files and callers, facts with `path:line`, risks, scope, done when, questions with a
recommended answer. `second-analysis` checks the sections and retries once on an empty or invalid
answer.

After reading the code, the lead runs `second-analysis wait` and goes through each point it lacks. A
claim about the code is checked in the code and kept if true; it never becomes a question for the
user. A decision joins the lead's list for step 7. When the second reading fails, the brief says so
and the run goes on. `--second on|off` on `req-prep open` overrides the size.

### 4.3 Why the skill is this small

On PROJ-731 a plain prompt beat the old skill 45 to 40 of 60 in a blind judge, and was faster (8.7
against 13.4 minutes). The old skill made the model follow about 1,700 lines across 6 small skills
and 3 module texts. Those lines told it how to read (a file budget, "stop as soon as answered"), so it
read less deeply than a plain prompt. Hence rule R1: the skill keeps only what a plain prompt does not
do: the second reading, the user's decisions, and a fixed, checked output.

A later loop on toy repos (company Sonnet, 2–7 minutes per run) turned each failure into a script
rule:

| Seen in a run | Script change |
|---|---|
| `status ready` on a brief that failed doc-check | `intake-state done 15` refuses (exit 4) |
| a brief with no `Risks:` or `Files:` that still passed | `doc-check` needs the skeleton's label lines |
| a bug brief that left out `Not used for a bug.` | the labels above that line are all or none |
| a bug sized Small; a size recorded as chosen by the agent | `req-prep open`: kind bug ⇔ size Bug; `--size-by user\|tier\|kind` |
| `--help` calls before every script; a search for the skeleton | `req-prep` prints the later commands with paths filled in |
| the `code_facts.md` header written by hand | `req-prep open` writes it |
| a brief marked ready with a blocking question waiting for the PM | `done 15` also needs `qledger gate` |
| a good second reading refused for "blocking for billing, not for access" | `second-analysis` accepts a note after the blocking field |
| the agent recorded as "you", which the scripts read as the person | the skill says `user` for the person |

Turns per run fell from 57–80 to 27–32.

**Blind comparison with a plain prompt (2026-12-07).** Three small toy tasks, company Sonnet for both
arms, the same stub requester (it takes every recommendation), checks written before the runs, and a
company Opus judge on each task twice with the order swapped. No verdict flipped with the order.

| Task | Checks (of 5): plain · skill | Score (of 100, both orders): plain · skill | Cost: plain · skill | Time: plain · skill |
|---|---|---|---|---|
| CSV export | 5 · 5 | 75 · 74 | $0.49 · $1.05 | 106 s · 218 s |
| Deactivate a user | 5 · 4 | 57 · 82 | $0.56 · $0.99 | 148 s · 219 s |
| Slow user list | 3 · 5 | 53 · 80 | $0.36 · $0.94 | 62 s · 171 s |

The skill wins on decisions put to the requester and on checkable done-when lines; the plain prompt
is a little more accurate and gives more build detail (CSV escaping, the SQL itself). The skill costs
about 2.1 times as much and takes about 1.9 times as long, under the 3x limit of the promote rule.
Limits: one run per arm, toy repos of two or three files, a requester that never pushes back, and
output shapes that show which arm wrote which. Still to do: one or two real tickets.

**Rerun with the thin session and a worker subagent (2026-12-07).** Same tasks, same plain-prompt
runs, same judge setup. The worker chose Standard for the deactivate task (so the second reading
ran) and Bug for the slow list.

| Task | Score (of 100): plain · one agent · session + worker | Cost: one agent · session + worker | Time: one agent · session + worker |
|---|---|---|---|
| CSV export | 70 · 74 · 73 | $1.05 · $1.42 | 218 s · 304 s |
| Deactivate a user | 49 · 82 · 87 | $0.99 · $1.62 | 219 s · 413 s |
| Slow user list | 50 · 80 · 86 | $0.94 · $1.82 | 171 s · 440 s |

Quality held or rose a little; cost rose about 1.6 times and time about 1.9 times. The session made
6 to 15 tool calls and the worker 53 to 58, so the reading did leave the session, but the session's
own context still reached 46k to 73k tokens. That is the expected trade: the pattern exists to keep the
main session small (`docs/session-worker-pattern.md`), and its bar is better quality than a plain
prompt with a somewhat slower run. It meets that bar on these tasks: better on two, equal on one.

## 5. The brief

`modules/document/standards/brief/standard.md` and `skeleton.md` define the type. `doc-check --type
brief` checks the sections. Adding the type also adds its row in the document module README and its
entries in `docs/doc-module-map.md` (checked by `tests/test-doc-links.sh`).

| # | Section | Content | Rule |
|---|---|---|---|
| 1 | Source | each source with its link or key, who asked, the date, and its file in `inputs/` | never a paraphrase; a long PRD is pointed to, not copied |
| 2 | Kind | `feature` or `bug`, with the reason | decided at step 3 with the size |
| 3 | Goal | why the work is wanted, one or two lines, in our own words | if it cannot be written, stop and ask |
| 4 | Meanings | only when the input could mean two or three things: each meaning, and the sign that tells them apart. Which one we take and why. Otherwise "None" | from pstack `reframe` step 1 |
| 5 | Smallest change | the least work that meets the goal | more scope needs a reason from a source |
| 6 | Current state | what the code does today, as `CF-N` facts, then `Risks:` (what goes wrong when the smallest change meets today's code, each with a `CF-N` and where the brief handles it). For a bug: expected behavior, actual behavior, steps, where seen, and **where the expectation comes from** | a bug with no source for its expectation is a product question, not a defect: stop |
| 7 | Scope | `In:`, `Out:` (never empty for a feature), then `Files:` (where the change lands and why) | a bug writes only `Files:` |
| 8 | Done when | checkable conditions: a test, a command, a visible result | not "the agent says it works"; from pstack `sharpen` point 4 |
| 9 | Constraints | repos, compatibility, deadlines, things not to touch | |
| 10 | Questions | one line with the ledger counts: open, blocking, assumed | the questions stay in the ledger, never in the brief |
| 11 | Route | the confirmed tier and each axis value, with its signal | written from `agora.json` only |

Open questions and assumptions stay in the ledger. The brief points to it (section 10) and does
not copy it. The full rules are in `modules/document/standards/brief/standard.md`.

**What the first document step reads.** `sdd-requirements` and `prd-refine` read the brief, the
ledger, every `inputs/source-N.md` and `code_facts.md`. For a PM's PRD the content (flows,
requirements, business rules) is in the source; the brief adds the goal, the scope, the facts and the
route. Their sections are filled like this:

| Brief or ledger | Spec section | PRD section |
|---|---|---|
| Goal, Smallest change | 1 Problem statement & goal | 1 Problem & goal |
| ledger `assumed` | 2 Assumptions | 6 Assumptions |
| Current state | used by the FRs | 13 Codebase findings |
| Scope, out | 6 Out of scope | 11 Out of scope |
| Done when | EARS acceptance criteria | release criteria and acceptance criteria |
| Constraints | 5 Non-functional constraints | 9 Non-functional, 10 Dependencies & risks |
| ledger `open` | 7 Open questions | 14 Open questions |

**A bug** gets no spec. `fix` reads brief section 6 as the start of its phase 1, and keeps steps 3
and 4 (read the path, name the line). Once you agree the fix plan, `outputs/fix.md` is the source of
truth (R7).

## 6. Where the files live

```
docs/agora/.staging/<timestamp>/   from req-prep stage; removed by req-prep open
docs/agora/<slug>/
  agora.json                  suite (pending until the route), source type, route, stage,
                              intake_step, intake_rounds, repos
  inputs/source-N.md          word for word, from source-fetch
  inputs/design/              exported artifacts, as today
  outputs/requirement.md      the brief
  outputs/questions.md        the ledger
  outputs/code_facts.md       typed CF-N facts
  outputs/second/              the second reading (Standard and Large)
```

`workspace-stage` adds the files of the route at step 9. `resolve-config` already accepts any
`suite` value, so `suite: pending` needs only a test that the freshness gate still reads
`git_base_ref`.

**Several inputs, until D10 is decided.** Grouping stays in the runner, as today. The runner runs
`source-fetch` (a script) for each input into staging. It groups from the staged text, with its own
guess of the kind, as orchestrator step 2 does today. Then it calls `req-clarify` once per group and
passes the staging folder (`--staged`), so `req-clarify` skips its own fetch. When the sources of one
group turn out to be different kinds, `req-clarify` stops and asks. So each feature gets one folder. D10 decides later whether
grouping moves into the intake, after the code map.

## 7. Questions: facts are looked up, decisions are asked

Every open point is either a **fact** or a **decision**, and the lead sorts it itself:

| Kind | Meaning | What the lead does | Ledger |
|---|---|---|---|
| Fact | the code, a source, git or a read-only command can settle it | finds it and writes a `CF-N` or cites the source; never asks the user | nothing, or `answered` by the source or `CF-N` |
| Decision, cheap | a careful engineer could settle it, and a wrong guess is cheap to undo | records it without `--blocking`, then `assume … --by agent` | `assumed`, by `agent` |
| Decision | only a person can settle it, and a wrong guess changes what gets built | asks the user in the question dialog, at most 4 per call, recommendation first | `open`, then `answered` by `user (round n)` |
| PM decision | business intent the user does not own | offers "Ask the PM" | `ask-pm` |

Decisions are asked in **rounds**: a round holds every decision whose prerequisites are settled. When
an answer opens a new decision, the next round asks it. Quick asks at most one round. A blocking
question that is still open, or waiting for the PM, keeps the brief `draft`: `qledger gate` fails and
`intake-state done 15` refuses.

You see every assumption at the spec or PRD sign-off: `qledger gate` prints each `assumed` question in
full (section 9.1).

### 7.1 Typed facts

A `CF-N` states what today's code does, not what the change will touch. So `route-signals` counts
only the repos and the contract consumers from the facts. What the change touches (rows 9 and 11 of
section 8.2) `req-clarify` judges from brief sections 5 and 7. The lead writes each fact in one
line format:

```
- CF-N · L2 · repo: backend · path: app/Http/Controllers/InviteController.php:42 · surface: endpoint · <the fact>
```

The `surface` values are `screen`, `endpoint`, `command`, `table`, `event`, `config`, `job` or `none`.
A fact about a contract adds `· consumers: <repo>, <repo>` as its last field, and names the fact in
the consumer repo that shows the call: `(caller: CF-M)`. An L3 fact holds the path it read as a chain
(`a.php:1 → b.php:2`). An L4 fact comes from a run and points to its output
(`outputs/probes/Q-N.txt:1`). A wrong fact is never edited: a new fact says `replaces CF-N`. The rule
lives in one parser, `modules/codebase/scripts/facts.py`, used by `code-facts` and `route-signals`.

## 8. The route

### 8.1 Two axes

| Axis | Values |
|---|---|
| What doc | `spec`, `prd` |
| How doc | `design short`, `design full`, `edd` |

The axes are not fully free. **A PRD always takes an EDD**: today's EDD standard covers one repo too,
and a PM's PRD needs a contract view for the team. A spec can take any how doc. A one-repo spec can
need an EDD, because another team uses its API.

A spec never holds the "how": the spec standard says "capture WHAT, not how". So every spec route
writes a separate `design.md` (or `edd.md`), and no plan step changes.

### 8.2 Signals: one rule per row

`req-clarify` uses the rows in order at step 9. `route-signals` counts what it can; the lead judges the
rest from the brief and the facts.

| # | Signal | Decision |
|---|---|---|
| 1 | You named a tier ("make this Small"), or a suite (`--suite prd`, or the stage skill you started) | a tier is fixed as named. A suite fixes only the what doc (`sdd` → `spec`, `prd` → `prd`, `fix` → tier Bug). The other rows still run, and the proposal records both what you named and what the signals say |
| 2 | The kind is `bug` | tier Bug |
| 3 | The source type is PRD | what doc `prd` |
| 4 | The source type is PM ticket, with product decisions in it | what doc `prd` |
| 5 | People outside the dev team must sign off what is built | what doc `prd` |
| 6 | None of rows 1 to 5 fixed it | what doc `spec` |
| 7 | What doc is `prd` | how doc `edd` |
| 8 | A contract crosses repos: a `CF-N` with consumers in another repo | how doc `edd` |
| 9 | Two possible designs, a migration, a public interface change, or more than one surface | how doc `design full` |
| 10 | None of rows 7 to 9 | how doc `design short` |
| 11 | How doc `design short`, no open question, one or two files, and a plain done condition | tier Quick |

Repo count alone never makes the what doc `prd`. Then the axis values give the tier:

| What doc | How doc | Tier |
|---|---|---|
| spec | design short | Small, or Quick when row 11 holds |
| spec | design full | Standard |
| spec | edd | Standard + EDD |
| prd | edd | Large |

### 8.3 Tiers: the supported routes

`route-set` accepts only these rows.

| Tier | Documents | Planning review | Sign-offs | Recipe |
|---|---|---|---|---|
| Quick | spec short, design short, one task | one a builder round on spec, design and task together | the three in one message, three yeses (D11) | quick |
| Small | spec short, design short, tasks | a builder round on the spec; design and tasks written directly, as today | spec, design, tasks | small |
| Standard | spec, design, tasks | the review loop | spec, design, tasks | sdd |
| Standard + EDD | spec, EDD, tasks | the review loop, with `contract-check` | spec, EDD, tasks | sdd with `design(doc: edd)` (section 8.6) |
| Large | PRD, stories, EDD, steps | the review loop, with `prd-trace` and `contract-check` | PRD, stories, EDD, plan | prd |
| Bug | brief, fix plan | one review of the fix plan | the fix plan | fix |

The Quick and Small rows match proposal section 8.3. Code review at build and verify never shrinks,
whatever the tier.

### 8.4 When the route stops for your yes

The route is shown in every run. The run **stops for your yes** only when:

- the proposal has `prd` or `edd`, or
- the signals say something other than the suite you named, or (only in a folder with no size)
  the tier you named (row 1), or
- a stage skill proposes a tier change mid-run (section 8.5), or
- the signals give a bigger tier than the size you chose at step 3 (section 4.1).

When the feature has a size, row 1's tier is that size. The proposal never goes below it, and a size
you chose needs no second yes at step 9 unless the signals ask for more. A question waiting for the
PM counts as outside sign-off (row 5).

Otherwise the run goes on, as today's sizing does. You may pick a smaller tier than the proposal.
`route-set` records the proposal, your choice and the reason, as a `decision` record. This keeps
today's rule "prd only when you ask for it", now as "prd only on your yes".

### 8.5 When the tier changes mid-run

A stage skill that finds a fact that changes the tier stops and shows it. On your yes,
`/eureka:req-clarify --reroute <folder> --reason "<fact>"` runs `route-set` (with the first stage to sign
again) and `workspace-stage`:

| Change | Files kept | You sign again | Written new | Tasks and code already built |
|---|---|---|---|---|
| Quick → Small | spec, design | spec, design | tasks, if more than one | kept; checked against the new tasks |
| Small → Standard | spec | spec, after a full review loop | design full | tasks written again from the new design |
| Standard → Standard + EDD | spec | spec stays signed | EDD, in place of the design | tasks written again from the EDD |
| Standard (+ EDD) → Large | the old sdd outputs move to `history/sdd/`; the spec becomes a source of the PRD | | PRD, stories, EDD, steps | steps written new; built code stays in the branch and the steps name it |
| Bug → a feature tier | the brief and `fix.md` (as a source) | | `req-clarify --reroute` asks the new decisions and updates the brief first, then the documents of the new tier | a fix already built stays; the tasks name it |

"Files kept" means the file stays in the folder. A kept file in "You sign again" goes through your
sign-off again. A change to a smaller tier happens only on your request.

### 8.6 Changes this needs outside the module

| Change | Where |
|---|---|
| `design` gets a setting `doc: design \| edd` | `design` module, sdd recipe |
| The EDD standard accepts a spec as its upstream: `FR-N` where it needs `PRD-N`, `S-N.AC-M` and `BR-N`; the Status rule names "the linked spec or PRD" | `standards/edd/standard.md`, `contract-check` |
| `sdd-tasks`, `sdd-implement`, `sdd-verify` and `sdd-verify-fix` read `edd.md` when the route has `edd` | those skills |
| `prd-publish` accepts an sdd feature with an EDD: it checks the route, not the prd stage order | `prd-publish` |
| The spec standard: every FR traces to an `inputs/source-N.md` or a ledger answer, in place of `inputs/requirements.md` and `## User Response — Round N`. The PRD standard and skeleton change the same way for `inputs/prd_raw.md` | `standards/spec/`, `standards/prd/` |
| A test that `suite: pending` still resolves `git_base_ref` | `tests/test-resolve-config.sh` |
| Tests that pin today's text: the init skills and templates, the review prompts | `tests/test-plugin-structure.sh`, `tests/test-review-prompts.sh` |
| The proposal's stale places: section 5.1 skill table (`req-intake`, `req-gaps`); recipes 8.1 to 8.3 (step 0 `workspace` before `requirement`, and the investigate row); section 8.4 routing rule; section 5.11 `workspace`; section 5.14 records row; section 11 phase 4 and D8 (`my-call`); D13 | `modules-design.md` |

Standard + EDD needs the first four rows of the table. It is the largest change outside the module, so it is open
point Q7.

## 9. Contract

| Field | Value |
|---|---|
| Abilities | `req-clarify` (the only skill); scripts in section 3.2 |
| Inputs | the staged sources, `code_facts.md`, the ledger |
| Outputs | `outputs/requirement.md`, `outputs/code_facts.md`, `outputs/questions.md`, `outputs/second/` (Standard and Large); the size and the route in `agora.json` (through `intake-state` and `route-set`) |
| Records | `question` (raised, answered, assumed); `decision` (the route: proposal, your choice, reason) |
| Settings | `--second on\|off` on `req-prep open` (default: Standard and Large only) |
| Mechanical checks | `doc-check --type brief`; `doc-store check` on the brief (sources get `doc-store redact` only, because a quoted ticket may hold words the check refuses); `qledger gate`; `route-set` refuses an unknown route |
| Stops | a source cannot be fetched; the folder exists; the branch is far behind; the input cannot be restated; it may already be built; a bug's expectation has no source; a blocking question is open; the route needs your yes (section 8.4) |
| Tests | `tests/test-requirement.sh`, offline: the brief standard and skeleton, `doc-check` label lines, `req-prep` (stage, open, refusals, commands), the `intake-state` gates, `second-analysis` checks, `route-signals` counts, `route-set` refusals, resume; `skill-lint` on `req-clarify` |

### 9.1 `qledger` changes

1. Four texts name the PRD or the PM and must name "the document": the gate text, the `render-pm`
   greeting, the help text, and the fixed text "assumed — PM to confirm" that `assume` writes.
2. `assume` takes `--by`, like `answer`.
3. Each question gets a `**Kind:** user | code | run` field; a `run` question also gets a
   `**Probe:**` line with the command. Headings stay `Q-N`, so the parser does not change.
4. `--affects` accepts a brief section (`brief:7`), because no `FR-N` or `PRD-N` exists at intake.
   `--recommended` may be empty for kind `code` and `run`. A `**Group:**` field holds the group that
   the caller proposed.
5. `gate` prints each `assumed` question in full: the question, the answer, who decided, and what it
   affects. Today it prints only the ids.
6. `--by` stays free text, so today's `user (qa-NN)` still works. The sign-off list groups by the
   first word: `agent`, `user` or `you`, `PM`, `source`, `CF-`. This replaces the `my-call` status
   the proposal planned (D8): `assumed` by `agent` means the same, with one status fewer.
7. `prd-refine` and `tests/test-qledger.sh` change with it.

## 10. Changes after sign-off (amend)

**Before the first sign-off**, new information runs `req-clarify` again on the same folder.
`workspace-scaffold` adds the new source as the next `source-N` and runs `intake-state rewind 5`, so
the intake goes on from step 5 with the new facts. `tests/test-requirement.sh` covers this rewind.

**After sign-off**, the signed document is the source of truth (R7). Today's rule stays: the stage
that finds the problem amends the signed document itself, with the `amend` script. It never
hand-edits the approved body. Under this design:

1. New information from you or the PM: `source-fetch` stores it (a new flag, `--amend <source>`, on
   the stage skill you run).
2. The stage adds the questions it raises with `qledger` and asks yours.
3. `amend` writes the change: `correction` for a fact about the code, with evidence; `scope-change`
   for behavior, which needs your `--approved-by`.
4. When the tier must change, the stage stops and proposes `req-clarify --reroute` (section 8.5).
5. The stage states what it did about each stale artifact in `--impact`, as today.

## 11. What moved from where (history)

| Today | Goes to |
|---|---|
| orchestrator step 1 (intake, kind, restate) | `req-clarify` |
| orchestrator step 2 (grouping) and step 3 (order) | stay in the runner until D10 |
| orchestrator step 2b (Quick / Small / Project) | `req-clarify` step 9 and the tiers |
| `jira-to-agora` steps 2 to 5 and 8 | `req-prep` (`source-fetch`, `workspace-scaffold`) and `req-clarify` |
| `jira-to-agora` as a skill | a stub that prints `/eureka:req-clarify <key>` and stops; its fetch-only use (Jira text in a session without the Atlassian tools) points to `source-fetch` |
| `sdd-init`, `prd-init` as skills | stubs that print `/eureka:req-clarify <input> --suite sdd` (or `prd`) |
| `fix` calling `jira-to-agora --intake-only` (a bigger skill calling a bigger skill) | `fix` reads a folder made by `req-clarify`; for a bare key it still uses `jira-to-agora --intake-only` |
| `fix` phase 0 (scaffold, already fixed) and phase 1 steps 1 and 2 | `req-prep open`; brief section 6 |
| `sdd-init`, `prd-init` and `fix` phase 0 dialogs (folder exists, branch behind, repo set, `.gitignore`, publishing targets) | `req-prep` (folder, branch, repos) and `req-clarify` step 9 |
| `inputs/requirements.md`, `inputs/prd_raw.md`, `inputs/report.md` | `inputs/source-N.md` |
| `prd-refine` question protocol | `req-clarify` step 7 |
| `sdd-requirements` questions in prose and `## User Response` | the ledger, through `qledger` |

## 12. Open points for you

| # | Question | My recommendation |
|---|---|---|
| Q1 | Route by two axes, signal rules and six tiers (section 8), not size alone | yes |
| Q2 | Every spec route writes a separate design or EDD, because a spec holds no "how" | yes |
| Q3 | A bug gets a short brief and the fix recipe, no spec | yes |
| Q4 | `assumed` by `agent` for cheap reversible choices, shown in full at sign-off; it replaces `my-call` | yes |
| Q5 | `req-clarify` takes one input and scaffolds a neutral folder; the route adds the suite's files | yes |
| Q6 | `jira-to-agora`, `sdd-init` and `prd-init` become stubs that point to `req-clarify` | yes |
| Q7 | Standard + EDD: an sdd feature can have an EDD (four changes in section 8.6) | yes, as its own later step |
| Q8 | The route stops for your yes only for `prd`, `edd`, a tier you did not name, or a mid-run change | yes |
| Q9 | A PRD always takes an EDD | yes, as today |

## 13. Review log (history of the first design; names removed pieces)

### Round 1

- **codex: CHANGES, 4 blockers, 7 more findings.** All accepted: one input per run; staging before
  the slug; a closed table of routes; `route-set`; `prove-probe`; Quick as in proposal 8.3; the gate
  prints assumptions in full; `doc-check`; the amend path; autonomy, resume and failures; a word list.
- **fable: not reviewed** (it could not read the worktree). Its check of today's code removed the
  "design section" route (a spec holds no "how"), found three PRD texts in `qledger`, found `fix`
  calling `jira-to-agora`, and dropped "chore" as a kind.

### Round 2

- **codex: CHANGES, 1 blocker.** F-1, F-2, F-4, F-5, F-8, F-11 resolved. Accepted and fixed:
  - `prd` with `design short` had no row; now a PRD always takes an EDD (F-3).
  - The Quick review matches 8.3 (F-6).
  - `assume --by` was missing (F-7).
  - A spec that becomes a PRD (F-9): the tier change table.
  - Resume works with a step marker (F-10).
  - A third question round raises only review depth (N-1).
  - The neutral `agora.json` (N-2).
- **fable: CHANGES, 2 blockers, 26 more findings.** All accepted:
  - The bug path and the `prd` + `design short` gap (F-1, F-2).
  - Dialogs taken out of scripts and abilities, with intake steps 3, 4 and 13 (F-4, F-5).
  - `jira-to-agora` as a stub, not an alias (F-3).
  - The amend rule kept as today (F-6, F-15).
  - Resume with `intake-state` (F-8).
  - A short path for bugs and Quick (F-9).
  - Typed facts and the source type moved to `req-classify` (F-10).
  - `source-fetch` details (F-11).
  - Modes of `code-answer`, and `req-sharpen` on any text (F-12).
  - The `qledger` list completed (F-13).
  - Small without a loop (F-14).
  - The `agora.json` owner (F-16).
  - EDD changes listed (F-17).
  - What the first document reads (F-18).
  - A complete signal table (F-20).
  - The tier change table (F-21).
  - The route stop rule (F-22).
  - Grouping until D10 (F-23).
  - The repo set before the map (F-24).
  - Intake steps as module text, so a stage started by hand gets a brief (F-25).
  - The smaller gaps (F-26).
  - The proposal's stale places (F-27).
  - Plain words (F-28).

### Round 3

- **codex: CHANGES, 1 blocker.** All seven round-2 findings resolved. Accepted and fixed:
  - A bug brief keeps all ten headings, so `doc-check` passes (N-3).
  - The source type is stored in `agora.json` and read by `req-route` (N-4).
  - The code map can send the intake back to the repo step (N-5).
  - `intake-state rewind` for new information before sign-off (N-6).
  - A named suite fixes only the what doc; a named tier fixes the tier (N-7).
- **fable: APPROVED, with 14 notes.** All accepted:
  - `route-set` writes the first stage; the intake marker has its own key (N-1).
  - The intake runs only with no `agora.json` or `suite: pending`; the init skills become stubs; a kind mismatch stops (N-2).
  - Resume through step 3 without a dialog (N-3).
  - `route-signals` counts only repos and consumers (N-4).
  - The runner stages the sources before grouping (N-5).
  - A full bug brief, with `workspace-stage` (N-6).
  - The smaller notes N-7 to N-14: the row 1 wording, the repo step order, the `.gitignore` check moved to step 1, redaction, `qledger` fields, read-only probes, the tier change table, and the lists in section 8.6.

### Round 4

- **codex: APPROVED, 0 blockers.** N-3 to N-7 resolved.
- **fable: APPROVED, 0 blockers.** All 14 notes resolved. Its wording notes are applied: the intake
  also runs when its marker is below step 15; resume goes on from step 6; exit 10 names the same key;
  R3 adds scripts; `--accept-behind` for a branch far behind; the `.gitignore` question is in step 1;
  the Rounds line names Standard + EDD. One note is left: cells such as "every stage skill that can
  change the tier" name a group, not each skill. The skill list follows when the stage skills are
  rebuilt.
