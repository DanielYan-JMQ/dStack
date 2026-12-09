# The `review` module, and the verify capabilities around it: design

**Date:** 2026-12-05
**Status:** design for discussion. Nothing is built. It details section 5.6 (`review`) and the run
parts of section 5.8 (`prove`) of [`modules-design.md`](modules-design.md), and follows its skill
levels (section 4.0 there). It also changes parts of that file; section 14 lists each change. Ids
such as M7 and M13 are decisions in that file (section 14 there). Review rounds of this file are in
section 18.
**Goal:** one way to get an outside judgment and one way to run a check, so every flow (spec, PRD,
EDD, design, plan, each diff, final verify, a bug fix, a stand-alone doc) reviews and verifies the
same way, as fast as the work allows.

## 0. Summary

- **A small skill is one capability with options.** A **procedure** (a review loop, the order of a
  verify, an adversarial check) is prose in the bigger skill that needs it. A bigger skill is small
  skills plus its own steps in prose, not a chain of small skills. When several bigger skills need
  the same procedure text, it goes into one **module text** file that they read, as
  `modules/requirement/intake-steps.md` does today.
- **Verify needs three capabilities**, so three small skills:

  | Small skill | Module | The one thing it does |
  |---|---|---|
  | `review-round` | review | gets an outside judgment on a target in one round |
  | `prove-run` | prove | runs something and keeps the receipt |
  | `drive-run` | drive | uses the real app like a user (exists) |

- The fixer is not a review skill. A document is fixed by `doc-write` with `mode: revise`, which
  replaces today's `fix_round`. Code is fixed by the stage that wrote it (later the `build` module).
- `review-gaps` and `prove-probe` fold into the new skills. `doc-review` and `doc-store review` are
  replaced. Every caller changes in the same migration step as the skill it calls (section 15).
- Reviewers that only read run as **CLI workers, all at once**. Reviewers that try to break code run
  as CLI write workers, each in its own git worktree, cut off from shared state. Runs that share a
  test database or an app instance run one at a time. Section 12 has the rules.
- A finding blocks only with proof. `ledger` already enforces this for `blocker` and `P1`; section
  9 says what each proof level means for a document and for code.

## 1. Words used here

| Word | Meaning |
|---|---|
| target | what is reviewed: a document, one or more diffs, or a plan (a set of task or step files) |
| reviewer | one outside model that judges the target. It never edits it |
| lens | what a reviewer judges against, and so what it returns (section 6.5) |
| round | one review of the target by 1 to 3 reviewers at the same time |
| finding | one problem a reviewer reports, with an id such as `B-4` |
| gate | `GATE: pass` or `fail`, computed by `ledger` from the open gating findings |
| proof level | how a claim was shown, L1 to L5 (section 9) |
| receipt | a short result block that a skill returns instead of a full report |
| stage dir | the folder that holds the rounds of one review loop (section 6.4) |
| CLI worker | a model started as a shell command through `bin/run-model.sh` (codex, `claude-auto-*`). It is not an Agent-tool subagent |
| lane | one independent check inside a verify: tests, live app, diff audit, trace |

## 2. Rules this design follows

| # | Rule | From |
|---|---|---|
| R1 | A small skill calls only scripts and never asks the user anything. It may start CLI workers through `run-model.sh`, because that is a script. It never starts an Agent-tool subagent | M7, M9 |
| R2 | A small skill is one capability. Its variants are options, not new skills | this design |
| R3 | A procedure lives in the bigger skill as prose. Text that two or more bigger skills share goes into a module text file; it is read, never called | this design; requirement design R4 |
| R4 | A bigger skill calls small skills and scripts, never another bigger skill | M7 |
| R5 | A bigger skill that reads a lot runs its work in one subagent when it starts in a main chat. A subagent cannot start another subagent, so work that needs Agent-tool subagents (scouts) starts from the main chat first | M13 |
| R6 | A reviewer judges; it never edits the target. The author of the target fixes it | prd file bus |
| R7 | Mechanical checks run before any model reviews | modules-design 5.6 |
| R8 | Only proof blocks: a `P1` at L1 or L2 is tracked but does not gate; `P0` always gates | `ledger` today |
| R9 | Every sign-off gate stays, at every autonomy level | modules-design 8.4 |
| R10 | Runs that share state (a test database, an app instance, its ports) never run at the same time | modules-design 5.8 |

## 3. What exists today

| Part | Where | What it does | Problem |
|---|---|---|---|
| `doc-review` | small skill, document | one round, 2 reviewers in parallel (`doc-store review`), redacted source copies, merged findings `P1/P2/P3`, tail `VERDICT: PASS\|REVISE` | only for docs; its own severity words; no ledger, so no ids across rounds |
| `doc-compose` loop | bigger skill (orchestrator) | `loop:N`: `doc-review`, check findings against the sources, `doc-write fix_round`, repeat N rounds | its own loop rules, not the ones of the flows |
| `review-gaps` | small skill, review | a fresh reader (default `claude-auto-sonnet`) lists up to 8 questions in a fixed line format, with coverage marks for eight areas | a separate skill for what is one lens |
| `codex-review` | skill | one codex review of an agora or superpowers artifact | a third way to run one reviewer |
| sdd stage reviews | prose in each `sdd-*` skill | author → one reviewer → triage, as Agent-tool subagents; from round 2 the reviewer's whole previous review is appended | no finding ids, no computed gate, prompts grow every round |
| prd file bus | prose in 5 skills (`prd-refine`, `prd-stories`, `prd-edd`, `prd-plan`, `prd-implement`) + `bin/ledger`, `bin/brief` | ids, write-once round folders, packets, delta review, computed gate, disputes, stagnation, proof gating | the rules are copied; sdd does not use them |
| sdd and prd verify | prose | deliberation: two reviewers blind, a cross-read, a merge into `outputs/code_review_final.md`, a vote | reviews the code by reading; the live run is not a required lane |
| `prove-probe` | small skill, prove | one read-only command per question, kept as a receipt | only read-only probes; tests and repros have no skill |
| `drive-run` | small skill, drive | start the app, drive one journey, keep the proof | none; it is the live lane as it is |

The best parts exist already (`ledger`, the file bus, `doc-store review`'s parallel runner), but
each flow wraps them in its own prose, and sdd does not use them.

## 4. What pstack teaches

pstack (`~/Tools/cursor-plugins/pstack`, commit `4d765844`) has one mechanism under four names:
**fan out N workers, collect, then check or combine.** `arena` builds N candidates and takes the
best parts; `interrogate` sends N adversaries to break a change; `swarm` runs N workers on slices or
a race; its swarm-verify runs fixed lanes. `interrogate` reuses `arena`'s phases word for word.
Often the goal is competing builds, not only checks. Here we take only the checking side; `arena`
belongs to the later `design` module.

| pstack idea | Here |
|---|---|
| A finding survives only when a run proves it (`interrogate`) | the `break` lens; the caller reruns each finding with `prove-run kind: confirm` |
| Keep every verified finding, no vote, merge findings with one root cause | the adversarial procedure (section 11.3) |
| Each adversary in its own worktree | `review-round` gives each `break` reviewer its own isolated worktree |
| A missing result is a gap, never a pass (`swarm`) | every receipt; the verify procedure |
| Verify lanes: rerun the gates, prove live, audit the diff; the verifiers never wrote the code | the verify procedure (section 11.2) |
| A full verify once; one verifier after a small fix; none for a wording change | the verify procedure |
| Block only on a problem you can show; the rest goes to follow-ups | R8, and `ledger`'s `late-minor` |
| A second opinion is the same prompt on another vendor's model | the default pair mixes vendors |
| A fresh worker per round, with the brief and the last report | every round starts new CLI workers with a packet |

We leave out Cursor cloud workers, `arena`'s generate-and-graft (later, in `design`), and "never
block on the human" (we keep the gates).

## 5. The pieces

### 5.1 Scripts (no judgment)

| Script | Status | Use |
|---|---|---|
| `ledger` | exists; changes in step 1 | ingest a round, packets, gate, disputes, stagnation, proof gating. Learns `P3` and reviewer `D` (section 6.4) |
| `run-model.sh` | exists | runs one model with the worker rules in front |
| `review-run` | **new**, from `doc-store review`'s runner | starts 1 to 3 reviewers at the same time, each in its own folder or worktree; waits; writes one status per reviewer (section 6.6). `--tail ledger\|gaps` says which last lines make an output valid |
| `brief` | exists | fills a prompt template; exits 3 on an unfilled slot |
| `doc-store redact` | exists | a redacted copy of one file |
| `probe-run` | exists | runs one probe command and writes its receipt |
| `prd-trace`, `plan-graph`, `doc-check`, `contract-check`, `qledger gate` | exist | mechanical checks |

### 5.2 Small skills

| Skill | Status | Options |
|---|---|---|
| `review-round` | new (section 6) | `mode`, `target`, `lens`, `reviewers`, `round`, `stage_dir`, `standard`, `context`, `already_checked`, `decisions`, plus lens options |
| `prove-run` | new; absorbs `prove-probe` (section 7) | `kind`: `probe`, `tests`, `repro`, `confirm` |
| `drive-run` | exists | `mode`: `once`, `up`, `drive`, `down` |
| `doc-write` | exists; `mode: revise` replaces `fix_round` (section 8) | `mode`: `new`, `revise` |

### 5.3 Module text and files

| File | Holds |
|---|---|
| `modules/review/README.md` | the module contract (8 fields) |
| `modules/review/reviewers.json` | moved from `modules/document/`; each reviewer has `preset` and `write_preset` |
| `modules/review/lenses/<lens>.md` | one reviewer prompt per lens, filled with `brief` |
| `modules/review/loop-rules.md` | the review loop (section 11.1) |
| `modules/prove/README.md` | the prove module contract (`prove-run`; later the acceptance check) |
| `modules/prove/verify-lanes.md` | the verify procedure (section 11.2) |

## 6. `review-round`

**Level:** small skill of the review module. It calls only scripts (`review-run`, `ledger`, `brief`,
`doc-store redact`, `git`). It never edits the target, never asks the user, and never starts an
Agent-tool subagent.

### 6.1 Modes

A caller that has other work to do while reviewers run (verify runs tests meanwhile) splits the
round, as `drive-run` splits up, drive and down.

| `mode` | Does | Returns |
|---|---|---|
| `once` (default) | start, then collect | the receipt |
| `start` | steps 1 to 4 of 6.3, with `review-run --background`; writes `round-NN/run.json` | `started: <stage_dir>/round-NN` |
| `collect` | waits for `run.json`'s reviewers (up to 36 minutes in 9-minute waits, as `doc-review` does today), then steps 5 to 8 | the receipt |

### 6.2 Inputs

| Input | Values | Default |
|---|---|---|
| `target` | `doc:<file>` (repeat to read several documents together, as the Quick builder check does) · `diff:<label>=<base>..<head>` (repeat for each repo) · `plan:<folder>` | required |
| `lens` | one lens for all reviewers, or one per reviewer (`codex=standard,fable=focus:codebase reality`) | `standard` |
| `reviewers` | 1 to 3 names from `modules/review/reviewers.json`, each at most once per round. A preset name is accepted as a reviewer too (section 13) | per lens (section 6.5) |
| `stage_dir` | the folder for this loop's rounds (section 6.4) | required |
| `round` | N, counted as `loop-rules.md` says. For `builder`: the next free `gaps-<n>` in the stage dir, as `review-gaps` counts today | 1 |
| `standard` | the files the `standard` lens judges against (section 6.5); repeat for several (a diff needs the project rules and the spec) | required for `standard` |
| `context` | files reviewers may read: sources, the brief, the spec for a diff. Each is copied redacted | none |
| `ctx_dir` | where the redacted copies go; the only folder reviewers read besides repos | `<stage_dir>/round-NN/ctx/` |
| `already_checked` | findings the caller rejected before, each with the source that contradicts it. A reviewer may raise one again only with new evidence | none |
| `decisions` | owner decisions reviewers must not raise again | none |
| `repos` | `label=path` of each repo reviewers may read (or, for `break`, check out) | the target's repos |
| `languages` | for a doc target: `en` or `en,zh` | `en` |

Lens options are in section 6.5. A missing required input returns `RESULT: needs input` with one line
per problem, and nothing runs.

Who makes the context files: the caller. A chat source is turned into a file first
(`doc-store chat turns --redact`), and a missing Jira, artifact or PR source is fetched first
(`fetch-jira`, `export-artifact`, `gh pr view`). `doc-compose` does this today inside `doc-review`;
after step 2 of the migration its orchestrator does it, before the first round. `review-round` only
redacts files it is given.

### 6.3 Steps

1. **Copies.** Each `context` file is copied with `doc-store redact` into `ctx_dir`. Code repos are
   read in place. Reviewers never get a raw transcript or an unredacted source.
2. **Snapshot.** A `doc` or `plan` target is copied into `round-NN/target/`; each diff is saved as
   `round-NN/target/<label>.diff`. Round N+1 shows the change against this snapshot.
3. **Prompt per reviewer.** Fill `lenses/<lens>.md` with `brief` and save it as
   `round-NN/brief_<letter>.md`. Reviewer letters are `B`, `C`, `D` in the order of `reviewers`; `A` is
   the author (prd file bus). Round 1 saves the mapping in `<stage_dir>/letters.json`, and later rounds
   keep it, because `ledger` ties every finding to its letter.
   From round 2 the prompt holds, as `docs/prd-suite.md` §4.5 says: the reviewer's packet
   (`ledger packet --for <letter>`), the change since the last round, the author's `changes.md`, and
   the path of the full target. It never holds the reviewer's whole previous review.
4. **Run.** `review-run` starts every reviewer at the same time (section 6.6). Each reviewer runs in
   its own scratch folder and gets its prompt on stdin. `review-run` passes `--add-dir` only for the
   folders `round-NN/target/` (diffs are saved there too), `ctx_dir`, and the repos. A reviewer never
   reads another reviewer's review of the same round, so the reviews stay independent; what it needs
   from earlier rounds is in its packet. For a read-only codex, `run-model.sh` passes no `--add-dir`
   (codex can read the whole disk), so for codex this rule holds only through the lens prompt.
5. **Clean.** Each raw output stays as `review_<letter>_raw.md`. The cleaned file
   `review_<letter>.md` keeps only the review lines and the tail. For `break`, a finding with neither
   a run nor a repro file is left out of the cleaned file and counted (`dropped: n`).
6. **Ingest** (lenses with `output: findings` that use the ledger, section 6.5):
   `ledger --stage-dir <stage_dir> ingest --round N --json`. A malformed review (exit 5, for example
   a gating finding with no proof level) is retried once with the ledger's error in the prompt.
7. **Questions** (`builder`): check the format (section 6.5), merge the readers' lists, write
   `<stage_dir>/gaps-<n>.md`.
8. **Clean up.** Remove `break` worktrees after moving their repro files to
   `round-NN/repro_<letter>/<label>/<path relative to the worktree>`, so each file keeps its repo and
   its place.

### 6.4 Files and the stage dir

| Caller | Stage dir |
|---|---|
| a flow stage (`sdd-requirements`, `prd-refine`, …) | `<feature_dir>/history/<stage>/` (as the file bus today) |
| `doc-compose` | `<doc_dir>/_reviews/<YYYYMMDD-HHMMSS>/`, rounds from 1 for each run. The reviews stay with the doc, as today; `meta.json` `reviews` points at them |
| a builder check | `<feature_dir>/outputs/gaps/` (as `review-gaps` today) |
| an adversarial check or a stand-alone check | `<feature_dir>/history/<check>/`, or a folder the caller names |

`doc-compose` passes `ctx_dir` = `<workdir>/review/`, so redacted source copies never land in the doc
folder, and that work folder stays the only one reviewers read.

Files in `<stage_dir>/round-NN/`: `brief_<letter>.md`, `review_<letter>.md`,
`review_<letter>_raw.md`, `status.json`, `run.json`, `target/` (documents, plan files or `<label>.diff`), `ctx/`,
`repro_<letter>/`, and `changes.md` from the author (section 8).

`ledger` changes in step 1 so that three reviewers work: the review file pattern accepts `d`, and
`packet --for` accepts `D`.

The finding grammar is `ledger`'s, with one severity scale (section 10):

```
- [B-4] [P1] PRD-3 AC-2 is not testable — Where: prd_final.md PRD-3 — Why: "fast" has no value — Proof: L3 — Fix: state a limit
```

### 6.5 Lenses

The lens decides what a reviewer is asked, what it returns, and which tail makes its output valid.

| Lens | The reviewer's question | Output and tail | Ledger? | Default reviewers |
|---|---|---|---|---|
| `standard` | Does the target meet the `standard` file? Each finding cites the rule | findings; `VERDICT:` + `BLOCKERS:` | yes | `default_pair` (`codex`, `fable`) |
| `focus:<text>` | the caller's question (prd's reviewer C: "codebase reality") | findings; the same tail | yes | `default_pair` |
| `security` | secrets, auth gaps, injection, data exposure, unsafe defaults in this target | findings; the same tail | yes | 1: `codex` |
| `builder` | Could you build this without asking the author anything? | questions; `GAPS: <n>` | no | 1: `sonnet` (`claude-auto-sonnet`) |
| `break` | Break this. Prove each finding with a run in your worktree, or write a repro (section 6.7) | findings with a command and output, or a repro file; the findings tail | no; a report (section 11.3) | 3: `opus`, `codex`, `fable`, each on its `write_preset` |

`standard` file per target: `modules/document/standards/<type>/standard.md` for a document type that
exists there (brief, spec, prd, edd, guide, system, digest). For `stories`, `design` and a `plan`,
the stage's own standard file stays in its skill until those types are added to the document
module (modules-design 5.3), and the stage passes that path. For a diff: the project rules
(`project_rules_dir`, through `build-context`) and the spec of the task.

**Builder lens options** (from `review-gaps`, unchanged): `purpose` (one line), `next_step`
(`plan` or `build`), `max` (default 8), `author_preset` (when it equals a reader's preset, that reader
becomes `codex`). Its output keeps today's contract, so `req-sort` and `req-compare` read it as they
do now: a `### Coverage` section with the eight areas, each `Clear`, `Partial` or `Missing`; question
lines `- G-<k> · <area> · <where> · <question?> · <why>`; the last line `GAPS: <n>`; origin
`gaps-<n>`. With two readers, the lists are joined, the same question from both is kept once, the
ids are renumbered, and an area takes the weaker coverage mark.

### 6.6 `review-run` statuses

| Status | When | Retry? |
|---|---|---|
| `ok` | exit 0 and the output ends with the tail of `--tail` | none |
| `no verdict` | exit 0 but the tail is missing | once |
| `invalid verdict` | `VERDICT: PASS` (or approve) while listing a gating finding | once |
| `timeout` | the time limit stopped it | once |
| `failed` | another non-zero exit, or empty output | once |
| `limited (until <time>)` | exit 7, `LIMITED-UNTIL` on stderr | **never**; the receipt gives the time |
| `stopped` | the caller stopped the run | never |

A reviewer that is not `ok` after its retry never counts as a pass. `run-model.sh` notes
`ANSWERED-BY` and `INDEPENDENCE degraded` are kept in `status.json` and shown in the receipt.

### 6.7 `break` reviewers and shared state

A `break` reviewer runs in a new git worktree of the target's repo, at the target's head, on its
reviewer's `write_preset`. `review-run` cuts the worktree off from shared state:

- no `.env` is copied, and the worker's environment sets each variable named in the project setting
  `isolation_env` to a value that cannot connect (a host such as `isolation.invalid`), never unset:
  an unset variable would fall back to a framework default or a tracked `.env.testing`, which points
  at the local shared database. The default list: `DB_HOST`, `DB_URL`, `DATABASE_URL`, `REDIS_HOST`,
  `REDIS_URL`, `APP_URL`, `MAIL_HOST`, `MAIL_MAILER`, `QUEUE_CONNECTION`, `AWS_ENDPOINT`. A command that
  reaches for shared state then fails at once;
- dependency folders (`vendor/`, `node_modules/`) are linked from the primary checkout, so code loads
  without an install. A link is not read-only: the lens prompt forbids writing outside the worktree;
- the lens prompt says what it may run (the code's own unit-level checks that need no database, a
  script that calls the code directly, static checks) and what it must not do: start a server or a
  container, leave the worktree, or read the primary checkout's `.env`.

The write presets run without a permission sandbox. So this guard stops accidents, not a worker
that ignores its prompt. That is why `break` runs only on request or for risky work, after the run
lanes, and why its runs that need shared state go through `prove-run confirm`.

`break` takes only `diff:` targets; for a `doc:` or `plan:` target it returns `RESULT: needs input`.
With several repos, each reviewer gets one worktree per repo.

A failure that needs the database or the app cannot be run there. The reviewer writes it as a repro
file in its worktree (the command and the output the intent requires) and reports the finding as
`Proof: repro <file>`. It survives step 5, and `prove-run kind: confirm` decides it (section 11.3).
An adversarial check never runs while a verify run lane or another `prove-run` runs (section 12).

### 6.8 Receipt

```
REVIEW: round <n> · lens <lens> · target <target>
  <letter> <reviewer>: <verdict> (P0 n, P1 n, P2 n, P3 n, Q n) | <status> [answered by <model>]
  new <ids> · resolved <ids> · disputes <ids> · escalate <ids> · dropped <n>
  files: <stage_dir>/round-NN/
GATE: pass | fail · STAGNATION: yes | no
RESULT: ok | needs input | failed (<reason>)
```

For `builder` the `GATE` line is `QUESTIONS: <n> · <file>`. For `break` it is
`FINDINGS: <n> run, <r> repro, <d> dropped`. `GATE: pass` needs every reviewer `ok`; a reviewer that
is not `ok` makes it `fail (reviewer <letter> <status>)`.

## 7. `prove-run`

**Level:** small skill of the prove module. It calls only scripts (`probe-run`, the project's test
command, `git`, `code-facts`, `record`). It never asks the user and never edits product code.

### 7.1 Inputs

| Input | Kinds | Meaning |
|---|---|---|
| `kind` | all | `probe`, `tests`, `repro`, `confirm` |
| `feature_dir` | all | the feature folder; receipts go to `<feature_dir>/outputs/runs/` (probes keep `outputs/probes/`) |
| `repos` | all | `label=path` pairs |
| `probes` | `probe` | as `prove-probe` today: `Q-7@backend=<command>` |
| `filter` | `tests` | optional: a test name or file; default the whole suite |
| `command`, `expect` | `repro` | the command or test that shows the bug; `fail` or `pass` |
| `findings` | `confirm` | finding ids, each with its command or repro file |
| `timeout` | all | seconds per command; default 60 for `probe`, 1800 otherwise |

The test command comes from a new project setting `test_command`, one per repo label (read through
`resolve-config`; added in step 5), else from a command the repo's `CLAUDE.md` names for running tests. With neither,
`prove-run` returns `RESULT: needs input (test_command)`. It never invents a test command.

### 7.2 Rules per kind

| Kind | Judge before it runs | Runs where | Result |
|---|---|---|---|
| `probe` | today's `prove-probe` rules, unchanged: read-only, local, no secret in the output, no test run, a control probe for an empty result | the repo, as today | an L4 fact per question in `code_facts.md`; the "what the lead does next" table of `prove-probe` stays |
| `tests` | the command is `test_command` of that repo, with only `filter` added | the primary checkout, which must be at the head under test (`git status` shows no change the caller did not make) | pass or fail, the failing test names, the saved output, an L4 evidence record |
| `repro` | the run rules below | the primary checkout | `as expected` or `not as expected` (`expect: fail` that passes is a stop) |
| `confirm` | the run rules below, for each finding's command or repro file | the primary checkout at the target's head, where `.env` and dependencies exist | `kept`, `dropped` or `not confirmed` per finding, with the output |

**Run rules** for `tests`, `repro` and `confirm`. These commands may come from an outside model, so:

1. Run `probe-run --env --repo <label>=<path>` first, and refuse on `NOT LOCAL` or an unclear
   `UNKNOWN` (today's `prove-probe` rule 4).
2. Read each command and repro file whole, with any script it calls. A command whose effect cannot be
   read is refused.
3. Refuse a command that prints a secret or personal data, deploys, migrates or seeds a shared
   database, calls another machine, or uses `sudo`. Tests may write the local test database.
4. Run it through `probe-run --mode run` (new in step 5): the same masking as a probe, but its deny
   list allows a test run. The 200-line cap stays; the full output also goes to a `.full` file next
   to the receipt. Receipt files, in `<feature_dir>/outputs/runs/` (never overwritten; a second run
   gets `-2`, `-3`): `tests-<label>.txt`, `repro-<expect>.txt` (so 11.4's two runs are
   `repro-fail.txt` and `repro-pass.txt`), `confirm-<finding id>.txt`. `probe-run --mode run` takes
   the file name in place of `--qid`.
5. A repro file from `round-NN/repro_<letter>/<label>/<path>` is copied to the same path in that
   repo's primary checkout, run, and removed. When a file already exists at that path, the copy is
   refused and the finding is `not confirmed`. `git status` must show the same state after as before.
6. A repro that needs the running app is not run here. The caller drives it with `drive-run`, or the
   finding is reported as `not confirmed`.

`tests`, `repro` and `confirm` may change the test database, so the caller runs them one at a time
(section 12). Every kind saves its full output and never counts an empty output as a confirmation.

### 7.3 Receipt

For `kind: probe` the receipt keeps today's `PROBE:` block and item lines (`partial`, `no answer`,
`skipped`, `refused`, `failed`), so the "what the lead does next" table stays valid. The other kinds
return:

```
RUN: <kind> · <n> run · <p> pass/kept/as expected · <f> fail/dropped/not as expected · <u> not confirmed · <x> refused
  <one line per item: id or test, result, receipt file>
  record: PRF-<n>..PRF-<m> | not set up
RESULT: ok | needs input | failed (<reason>)
```

## 8. `doc-write mode: revise`

`doc-write` already has a fix round (`fix_round: yes` with `changes`, returning `not_applied`).
`mode: revise` replaces it:

| Today | After |
|---|---|
| `fix_round: yes` | `mode: revise` |
| `changes` (findings to apply) | `findings`: the author packet, `ledger packet --for author` |
| `not_applied` (findings the sources contradict) | a `DISPUTED` line with the source as evidence |
| none | `round`, `stage_dir` |

- After round N, `revise` writes `<stage_dir>/round-(N+1)/changes.md`: it creates that folder before
  the next `review-round round: N+1`. `ledger` reads `round-N/changes.md` as the answers to the
  findings open before round N, so the answers to round 1 live in `round-02/`.
- One line per open finding, in `ledger`'s grammar: `FIXED`, `DISPUTED` (with evidence: `file:line`,
  a stable id, a `§`, a source key, or a test result) or `NEEDS-USER`.
- It changes the document only where a finding points, and writes through `doc-store write` as today.
- A `NEEDS-USER` line names the question. The bigger skill adds it to the question ledger
  (`qledger add --origin <finding id>`), because only the lead records.

## 9. Proof levels

| Level | For code | For a document |
|---|---|---|
| L1 | stated | stated |
| L2 | points at the line | points at the line in the document |
| L3 | walked the failure path in the code | points at the line **and** the rule of the standard, the source key, or the code fact it breaks |
| L4 | ran it (a test, a command) | a mechanical check reports it (`doc-check`, `prd-trace`) |
| L5 | reproduced it in the running app | not used |

So a document finding gates when it names both the place and the rule or source it breaks. `ledger`
needs no change for this: the reviewer writes the level, and the lens prompt says what each level
means for its target.

## 10. Severity

Today: `blocker/suggestion/question` (prd documents), `P0/P1/P2` (code), `P1/P2/P3` (`doc-review`).

| New | Meaning | Gates? | Old words |
|---|---|---|---|
| `P0` | breaks something, unsafe, or loses data | always | `P0` |
| `P1` | must be fixed before sign-off | at L3 or higher | `blocker`; code `P1`; `doc-review` `P1` **and** `P2` |
| `P2` | should be fixed; not a gate | no | code `P2` |
| `P3` | a nit or suggestion | no | `suggestion`; `doc-review` `P3` |
| `question` | needs an answer, not a fix | no, but tracked | `question` |

`doc-review`'s `P2` maps to `P1`, because today a `P2` there forces `REVISE` and the loop fixes it;
the mapping keeps that behaviour. `ledger` learns `P3` and keeps reading the old words, so rounds
written before the change still replay. New rounds use only the new words.

## 11. Procedures (prose in bigger skills)

### 11.1 The review loop (`modules/review/loop-rules.md`)

Used by `sdd-requirements`, `prd-refine`, `prd-stories`, `prd-edd`, `sdd-design`, `sdd-tasks`,
`prd-plan`, `doc-compose` (`loop:N`), and later each diff in `build`.

1. **Round numbers.** Round N is the Nth time the target goes to review. Everything between two
   reviews (the author's fix, a question pass, a mechanical bounce) belongs to the next round's folder
   (the file bus rule).
2. **Mechanical checks first** (R7). A failure goes back to the author without a model call. It
   counts toward `max_rounds`, so the loop cannot run forever.
3. `review-round` with the step's lens and reviewers.
4. `GATE: pass` → stop, go to the sign-off.
5. `question` findings → `qledger add --origin <finding id>`; the bigger skill asks them by
   `modules/requirement/ask-protocol.md`, and the answers go to the author.
6. Open gating findings → the author fixes and writes `round-(N+1)/changes.md`:
   - a document whose type `doc-write` knows (brief, spec, prd, edd, guide, system, digest):
     `doc-write mode: revise`;
   - stories, a design, a plan: the stage's own author, until the type exists in the document module;
   - code: the stage's builder.
7. `review-round` with `round` + 1.
8. **Stop rules**, checked after each round:
   - the gate passes;
   - `max_rounds` is reached (the setting; its default in `resolve-config` is 5; `doc-compose loop:N`
     sets it to N);
   - an `escalate` id;
   - `STAGNATION: yes`: the gating count did not go down over the last 2 review rounds. With the
     default cap of 5 it can fire from round 3; with a cap of 3 or less it never fires before the cap.
9. **On a stop that is not a pass,** the bigger skill shows the open findings and asks: another round,
   accept with the findings as follow-ups, or stop. Escalated disputes are asked one by one, and the
   answer goes into `decisions.md` (`USER-WITHDRAWN`, `USER-KEEP`).

10. **Late findings.** A new non-gating finding after a reviewer's first review goes to
    `outputs/follow_ups.md`, or for a stand-alone doc to `<stage_dir>/follow_ups.md` and the report.

**A loop in a subagent (R5).** Everything that needs the user goes back to the main chat: `question`
findings and `NEEDS-USER` lines (step 5), prd's ASK step, a re-scout (a finding proves a scout fact
wrong; only the main chat can start scouts), and a stop that is not a pass (step 9). The subagent
writes all state to disk first, then returns `RESULT: needs input (questions | re-scout | stop)` with
the ids. The main chat asks, records the answers (`qledger`, `decisions.md`), starts any scout, and
then continues the loop: the same subagent through `SendMessage`, or, when that fails, a new loop
subagent. **Resume rule:** a loop always continues from the newest round folder in the stage dir and
the ledger, never from memory, so a new subagent picks up where the old one stopped.

**Builder check** (the brief, a Small spec, a Quick task): one `review-round lens: builder`; its
questions go to `req-sort`, and the bigger skill asks them. No loop.

**`doc-compose` modes.** `pair` is one `review-round` and no fix. `loop:N` is this loop with
`max_rounds` = N. Inside a run, a finding the author rejects is a `DISPUTED` line in `changes.md`, which
the reviewer's packet already carries. `already_checked` is only for a new run on a doc reviewed in an
earlier run: the `DISPUTED` lines of every `changes.md` of that run, found through the stage dir that
`meta.json` `reviews` points at.

### 11.2 Verify (`modules/prove/verify-lanes.md`)

Used by `sdd-verify`, `prd-verify` and `fix` phase 5.

1. **Scripts first, per flow:**

   | Flow | Scripts |
   |---|---|
   | prd | `prd-trace --check tests`, `contract-check` |
   | sdd | `plan-graph --strict` on the tasks |
   | fix | none |

   A failure is a finding at once.
2. **Start the read lanes:** one `review-round mode: start` with stage dir
   `<feature_dir>/history/verify/cycle-C/`, `target: diff:<label>=<base>..<head>` for every repo of the
   feature (so a cross-repo contract is seen in one round), and one lens per reviewer:
   `codex=standard,fable=standard`, plus `opus=security` for risky work. `standard` gets the project
   rules and the spec. `fix` skips this lane: its phase 4 already reviewed the diff.
3. **Run lanes, one after another** (they share the test database and the app):
   `prove-run kind: tests` → `drive-run mode: up` → one `drive-run mode: drive` per acceptance
   criterion with a user surface → `drive-run mode: down`.
4. **Collect the read lanes:** `review-round mode: collect`.
5. **Gaps:** a lane with no result is a gap, never a pass. `drive-run` returning `no-drive-skill` is a
   gap that names `/eureka:drive-setup`.
6. **Hand over:** the bigger skill writes `outputs/code_review_final.md`, which the verify-fix skills
   read today: the open findings from the ledger packet, the lane results, the gaps, and the kept
   findings of an adversarial check when one ran (11.3).
7. **Size:** the full set once, at the code-ready head. A re-verify cycle (`verify_cycles` ≥ 1) is
   round 1 of a new stage dir, `cycle-(C+1)/`: it reviews the fix-scoped diffs, runs
   `prove-run tests`, and drives only the journeys the fix touches. One reviewer (`codex`, lens
   `standard`) reviews the fix-scoped diffs, as pstack's single verifier after a small fix. No
   `changes.md` is written for code: verify-fix records its decisions as today. After a wording-only change: no lanes.

This replaces deliberation (cross-read and vote) as the verify step. Deliberation is not built now:
the ledger already sends a dispute to the user after 2 rounds. It can come back as a `review-round`
option if that proves too slow.

### 11.3 Adversarial check

On request, and in verify for risky work (a migration, auth, money, a cross-repo contract). It runs
after the verify run lanes, never at the same time.

1. `review-round lens: break` (default reviewers `opus`, `codex`, `fable`, each in its own isolated
   worktree, at the same time).
2. `prove-run kind: confirm` with every finding that has a run or a repro, one at a time.
3. Keep every confirmed finding; merge findings with one root cause. No vote.
4. Write `<stage_dir>/report.md`: the kept findings with command, output and the reviewers that found
   them, and per reviewer the dropped count and why. The kept findings go to the step's decide step.

The check writes no ledger: it is one round, and a dropped finding is never an open finding.

### 11.4 Bug fix (`fix`)

`prove-run kind: repro expect: fail` → the fix → `prove-run kind: repro expect: pass` →
`prove-run kind: tests` → `drive-run` for the reported surface. A repro that does not fail first is
a stop: the bug is not understood yet.

### 11.5 The two stages rebuilt first

| Stage | Main chat | Loop (one subagent, R5) | Reviewers |
|---|---|---|---|
| `sdd-requirements` | reads the brief and the ledger; asks the user; signs off | `doc-write type: spec` → the loop of 11.1 | B and C, both `standard` (spec standard), from `default_pair` or `agent_b_cmd`/`agent_c_cmd`; for Small, a builder check before the loop |
| `prd-refine` | starts the per-repo scouts (Agent-tool subagents, in parallel), then the loop subagent; runs the ASK step and the sign-off | `doc-write type: prd` with the scouts as context → the loop | B `standard` (PRD standard, product completeness); C `focus: codebase reality` with the scouts and repos as context |

The scouts stay as they are: they need tools in each repo, so they start from the main chat (R5),
before the loop subagent.

## 12. Where work runs, and what runs at the same time

| Work | Runs as | At the same time? |
|---|---|---|
| reviewers of one round (all lenses but `break`) | CLI workers on read-only presets | **yes**, all of them (`review-run`) |
| `break` reviewers | CLI workers on write presets, each in an isolated worktree (6.7) | **yes**, with each other; **never** with a run lane or a `prove-run` |
| the author or fixer | the bigger skill (or its loop subagent) | **never** two on one target |
| the review loop | the bigger skill; in one subagent when started from a main chat (R5) | one loop per feature |
| `prove-run tests`, `repro`, `confirm`; `drive-run` | the caller | **one at a time** |
| the read lanes of verify | CLI workers (`review-round mode: start`) | **yes**, alongside the run lanes |
| scouts and `code-answer` per repo | Agent-tool subagents from the main chat; `code-answer` per repo | **yes** |
| features | the runner | **never**: one feature at a time |

**Model per role:** reviewers on strong models from two vendors (codex and Fable by default); the
builder check on Sonnet; mechanical lanes run no model.

**Speed, from what exists:** mechanical checks before any model; delta review from round 2;
receipts instead of reports; read lanes run while tests run; no review for a Quick route whose
builder check finds nothing; one verifier after a small fix.

## 13. Reviewers

`modules/review/reviewers.json` (moved from `modules/document/`; `doc-store.py` and the
`EUREKA_DOC_REVIEWERS` variable follow it in step 1):

```json
{"reviewers": {
   "codex":  {"preset": "codex",              "write_preset": "codex-write"},
   "fable":  {"preset": "claude-auto-fable",  "write_preset": "claude-auto-fable-write"},
   "opus":   {"preset": "claude-auto-opus",   "write_preset": "claude-auto-opus-write"},
   "sonnet": {"preset": "claude-auto-sonnet", "write_preset": "claude-auto-sonnet-write"}},
 "default_pair": ["opus", "fable"]}
```

The default pair is a setting: `EUREKA_REVIEWERS_DEFAULT=a,b` in the environment, the project's `.env`
or the eureka-stack `.env` (in that order) replaces `default_pair`. Lens defaults (`security`,
`design` → `codex`; `builder` → `sonnet`) are in `lens_defaults`.

`claude-auto-fable-write` does not exist yet; step 7 adds it to `presets.json`.

**The `agent_*_cmd` settings.** Today `agent_a_cmd`, `agent_b_cmd` and `agent_c_cmd` (with the
`stages` overrides) pick the author and reviewer presets per stage. In a rebuilt stage:

- `agent_b_cmd` and `agent_c_cmd` give the default `reviewers` of that stage's loop (B and C). That is
  why `reviewers` accepts a preset name. `resolve-config` always resolves both (from its built-in
  defaults when nothing is set). Per key: when `--explain` reports a key's source as the built-in
  default, B takes the first entry of `default_pair` and C the second; when that gives the same preset
  as the other reviewer, it takes the other entry. A bare preset name has no `write_preset`, so `break` refuses it;
- `agent_a_cmd` no longer applies to a document stage: the author is `doc-write`, run by the loop
  subagent on the session's model. It still applies to code stages (the builder);
- `resolve-config` and its test change in step 3, for the two rebuilt stages first.

## 14. Changes to `modules-design.md`

Made when this design is approved:

| Section | Change |
|---|---|
| 4.0 | the examples name `review-round`, `prove-run`, `doc-write` (not `doc-review`, `review-gaps`, `prove-probe`); the rule "a small skill may start CLI workers, never an Agent-tool subagent" |
| 8.1 step 2, 8.4 | `review-gaps` becomes `review-round lens: builder` |
| 5.6 | the modes become lenses of `review-round`; adversarial runs as CLI write workers in isolated worktrees from the small skill, and its runs that need shared state go through `prove-run confirm`; deliberation is not built now |
| 5.8 | `prove-run` with four kinds; `verify-lanes.md` |
| 8.1 step 7, 8.2 step 7, 8.3 | verify lanes instead of deliberation |
| 14 (decisions) | M15: "a small skill is one capability with options; a procedure is prose in the bigger skill"; M16: "verify runs lanes (tests, live, diff audit), not a deliberation"; M10's `doc-review` becomes `review-round` |

## 15. Migration

Each step keeps `AGORA_SKIP_LIVE=1 bash tests/run.sh` green and changes the callers in the same step
as the skill they call.

| Step | Work | Callers and files changed |
|---|---|---|
| 1 | `review-run` (from `doc-store review`); `ledger` learns `P3` and reviewer `D`; `modules/review/` (README, `reviewers.json`, `lenses/`, `loop-rules.md`) | `doc-store.py` reviewers path and `EUREKA_DOC_REVIEWERS`; `tests/test-doc-store.sh`; `docs/doc-module-map.md` |
| 2 | `review-round` (all lenses but `break`); `doc-write mode: revise` replaces `fix_round` | `doc-compose` orchestrator (§5 loop, source copies before round 1, stage dir under `_reviews/`, the stop question as `needs input`); `intake-steps.md` step 15 and `req-clarify` (brief review: `review-round lens: standard`, type `brief`); `doc-review` and `doc-store review` removed; `tests/test-doc-links.sh`, `tests/test-plugin-structure.sh`, `README.md`, `modules/document/README.md`, `docs/doc-module-map.md`, `skills/doc-compose/SKILL.md` (its description names `doc-review`) |
| 3 | `sdd-requirements` and `prd-refine` rebuilt (section 11.5); each gets a `**Level:**` line and leaves the not-yet-levelled list | `tests/test-plugin-structure.sh`, `tests/test-prompt-contract.sh` for the two stages; `bin/resolve-config` and its test (section 13, `agent_*_cmd`) |
| 4 | `review-gaps` becomes `review-round lens: builder` | `req-clarify` and `intake-steps.md` step 8 (where `review-gaps` runs only when the second analysis failed); `req-sort` and `req-compare` (they keep reading the same format, but name the new skill); `sdd-requirements` (Small) and `sdd-tasks` (Quick) **add** the builder check, which they do not run today; `review-gaps` removed |
| 5 | `prove-run` (four kinds); `prove-probe` becomes `kind: probe`; `test_command` setting (per repo) in `resolve-config`; `probe-run --mode run` | `req-clarify`, `intake-steps.md` step 9, `req-sort`, `code-answer`, `modules/requirement/ask-protocol.md`, `modules/codebase/scripts/facts.py`, `bin/probe-run` (comments and names); `prove-probe` removed |
| 6 | `verify-lanes.md`; `sdd-verify`, `prd-verify`, `fix` use it | `sdd-verify-fix`, `prd-verify-fix` (they read `outputs/code_review_final.md` as now; check their wording); deliberation prose leaves the verify skills |
| 7 | the `break` lens (6.7) and the adversarial procedure; `claude-auto-fable-write` preset; the `isolation_env` setting | `presets.json`; `bin/resolve-config` and its test |
| 8 | `prd-stories`, `prd-edd`, `sdd-design`, `sdd-tasks`, `prd-plan` move to `loop-rules.md`, one stage per step | each stage's prompt contract test |

Design docs that name the removed skills (`docs/requirement-module-design.md`, `docs/modules-design.md`)
are updated in the step that removes the skill. The test "no file names a removed skill" covers
`skills/`, `modules/`, `bin/`, `tests/` (except the test file itself, which holds the list of names)
and `README.md`. It does not cover `docs/`: review logs there
keep old names on purpose.

Cutover: a stage in the middle of a loop keeps its old format; the new format applies to a stage that
starts after the change (modules-design phase 3).

## 16. Tests

| Test | Proves |
|---|---|
| `tests/test-review.sh` (new, offline) | `review-run` starts reviewers at the same time (fake presets that sleep and print); each status of 6.6, with one retry and no retry for `limited`; `--tail ledger` and `--tail gaps`; `brief` refuses an unfilled lens slot; the builder merge of two lists |
| `tests/test-ledger.sh` (extend) | `P3` and the mapping of section 10; reviewer `D` in ingest and `packet --for D`; old rounds replay unchanged |
| `tests/test-plugin-structure.sh` | the new skills exist; levels follow the rule; no file names a removed skill |
| `tests/test-prove.sh` (new, offline) | `prove-run probe` refuses a write and a test run; `repro` with the wrong outcome stops; no `test_command` gives `needs input` |
| live, by hand | one doc loop on a real spec with codex and Fable; one verify on my_app with `drive-app`; one `break` round on a small diff |

## 17. Open points for you

| # | Point | Options | My lean |
|---|---|---|---|
| V1 | `break` and shared state | repro files confirmed one at a time (this design) / one test database per worktree, set by the caller | repro files, for now |
| V2 | `codex-review` | keep it as a stand-alone command / make it a thin call to `review-round reviewers: codex` | thin call, later |
| V3 | Where the loop stop question's exact text lives | each bigger skill / `loop-rules.md` | `loop-rules.md` |

## 18. Review log

### Round 1 (Fable): CHANGES, 3 P1, 19 P2, 5 P3

Fixed in this version:

| # | Finding | Change |
|---|---|---|
| 1 | `ledger` reads only reviewers a–c | 6.4: `ledger` learns `d` and `packet --for D` in step 1; test in 16 |
| 2 | intake step 15 and `req-clarify` still call `doc-review` | step 2 lists them, the two tests and the READMEs |
| 3 | `break` contradicted itself; unsafe in parallel | 6.7: isolated worktrees (no `.env`, hosts set to nothing, linked dependencies), `Proof: repro`, confirm one at a time; 11.3 runs after the run lanes |
| 4 | folder of `changes.md` | 8: answers to round N go to `round-(N+1)/` |
| 5 | read lanes could not run alongside the run lanes | 6.1: `mode: start / collect`; 11.2 uses it |
| 6 | no path from a dropped finding to the ledger | 6.3 step 5 cleans before ingest; `break` writes no ledger (11.3) |
| 7 | `doc-review` `P2` mapping changed `doc-compose` | 10: `doc-review` `P2` maps to `P1`; 9 defines doc proof levels; 11.1 step 10 says where a late finding of a stand-alone doc goes |
| 8 | stage dir did not fit `doc-compose` | 6.4: `<doc_dir>/_reviews/<run>/`, rounds from 1 per run, `ctx_dir` in the work folder; 11.1: `loop:N` sets `max_rounds`; the stop question returns `needs input` |
| 9 | source handling of `doc-review` | 6.2: the caller makes chat copies and fetches; `already_checked` and `languages` added |
| 10 | `doc-write` already has `fix_round` | 8: `revise` replaces it, with the mapping |
| 11 | migration missed files and the gaps format | 6.5 keeps the format; steps 4 and 5 list every file |
| 12 | builder lens dropped `review-gaps` options | 6.5: options, one Sonnet reader by default, the merge; 6.4 stage dir; 6.8 receipt |
| 13 | statuses and tails underspecified | 6.6: `invalid verdict`, `limited` with no retry, `--tail`, answered-by notes |
| 14 | no write presets; `reviewers: 3` | 13: `write_preset`; 6.5 and 11.3 name the three |
| 15 | `prove-run` had no spec | 7.1–7.3; `test_command`; `modules/prove/README.md` in 5.3 |
| 16 | one repo per diff | 6.2: `diff:<label>=…` repeats; 11.2 reviews all repos in one round |
| 17 | verify handover and verify-fix skills | 11.2 step 6 writes `outputs/code_review_final.md`; step 6 lists the two skills; step 7 covers re-verify cycles |
| 18 | loop rules gaps | 11.1: `max_rounds`, bounces count toward it, the `question` route |
| 19 | no standard for stories, design, plan | 6.5 says which file each stage passes; 11.1 step 6 names the plan's fixer |
| 20 | changes to modules-design not listed | section 14 |
| 21 | the step-3 rebuild was one line | 11.5 |
| 22 | "7 skills" | 3: 5 skills, named |
| 23 | the two Small/Quick stages do not call `review-gaps` | step 4 says "add" |
| 24 | `output`/`proof` were not free options | removed; the lens decides (6.5) |
| 25 | `doc-store review` with no caller; reviewers path | step 1 moves the path; step 2 removes `doc-store review` |
| 26 | verify scripts per flow; `fix` repeats the diff review | 11.2 step 1 per flow; `fix` skips the diff lane; `project_rules_dir` named |
| 27 | stagnation cannot fire before the cap | 11.1 step 8 says so |

### Round 2 (Fable): CHANGES, all 27 round-1 findings resolved; 7 new P2, 4 P3

| # | Finding | Change |
|---|---|---|
| N1 | isolation variables differ per project; the guard cannot stop a worker | 6.7: `isolation_env` setting with a default list; "stops accidents only"; prompt forbids leaving the worktree and reading the primary `.env`; "read-only" dropped |
| N2 | `confirm`, `repro`, `tests` lacked the probe safety rules | 7.2 run rules: `probe-run --env` first, read whole, refuse secrets and remote calls, `probe-run --mode run`; an app-level repro is `not confirmed` or goes to `drive-run` |
| N3 | what reviewers may read contradicted `ctx_dir` | 6.3 step 4: the exact `--add-dir` list; no reviewer reads another's review of the same round |
| N4 | verify had no stage dir; two lenses collided | 11.2: `history/verify/cycle-C/`, one round with a lens per reviewer; a reviewer at most once per round; re-verify is round 1 of `cycle-(C+1)/` |
| N5 | questions, ASK and re-scout inside the loop subagent | 11.1: the subagent returns `needs input (questions \| re-scout \| stop)`; resume rule from the newest round folder |
| N6 | `agent_*_cmd` settings not covered | 13: B and C give the default reviewers; A no longer applies to document stages; step 3 changes `resolve-config` |
| N7 | no fixer for stories and design | 11.1 step 6: the stage's own author until the type exists |
| N8 | builder files did not fit | 6.2: `stage_dir` required for every lens; builder round = next free `gaps-<n>`; `doc:` repeats |
| N9 | files naming removed skills | 14 adds 8.1 and 8.4; step 2 adds `doc-compose/SKILL.md`; section 15 says which design docs change and what the test covers |
| N10 | probe receipt words; one `test_command` | 7.3 keeps the `PROBE:` block; `test_command` is per repo |
| N11 | `break` on non-diff targets and several repos; kept findings | 6.7: diff only, one worktree per repo; 11.2 step 6 adds the kept findings |
| N12 | `pair` mode; `already_checked` vs `DISPUTED` | 11.1: `pair` is one round; `DISPUTED` inside a run, `already_checked` only across runs |
| N13 | `standard` as one file; letter rule | 6.2: `standard` repeats; 6.3: letters follow `reviewers`, saved in `letters.json` |

### Round 3 (Fable): APPROVE; all 13 round-2 findings resolved; 7 new P3, fixed here

The ids M1 to M7 below are Fable's finding numbers, not decisions of `modules-design.md`.

| # | Finding | Change |
|---|---|---|
| M1 | `--add-dir` does not limit codex; files passed as folders | 6.3 step 4: folders only, diffs in `target/`, prompt on stdin; for codex the rule is the lens prompt |
| M2 | "set to nothing" was unclear | 6.7: a value that cannot connect, never unset |
| M3 | `resolve-config` always resolves B and C; reviewers of `sdd-requirements`; bare preset for `break` | 13: a built-in default source means `default_pair`; `break` refuses a bare preset; 11.5: B and C |
| M4 | receipt file names | 7.2 rule 4 names them; rule 5 copies a repro in and leaves `git status` unchanged |
| M5 | `max_rounds` default is 5 | 11.1 step 8 says 5 and corrects the stagnation sentence |
| M6 | reviewers of a re-verify | 11.2 step 7: one reviewer, `codex`, lens `standard` |
| M7 | paragraph placement; test scans itself; `already_checked` source | paragraph moved after step 10; the test file is excluded; `already_checked` comes from the earlier run's `DISPUTED` lines |

### Round 4 (Fable, confirmation): APPROVE; all 7 round-3 nits resolved; 4 new P3, fixed here

| # | Finding | Change |
|---|---|---|
| K1 | repro file destination | 6.3 step 8 keeps `<label>/<relative path>`; 7.2 rule 5 copies to the same path and refuses when a file exists there |
| K2 | `already_checked` missed earlier disputes | every `changes.md` of the earlier run |
| K3 | default reviewers per key | 13: per key, B takes the first entry of `default_pair`, C the second, never the same preset twice |
| K4 | log labels | round 3 says rule 5, and notes that M1–M7 are finding numbers |

