---
name: prd-plan
description: Use to run the prd-suite plan stage after the EDD is signed off — derive a cross-repo DAG of small implementation steps (outputs/plan/step-N.md, one repo per step, explicit dependencies, backend-first unless contract-only) from the approved EDD, gated mechanically by plan-graph --strict and prd-trace --check plan, reviewed by one model, then user-gated. Invoked as /eureka:prd-plan. Triggers on "agora prd plan", "plan the implementation steps", "break the EDD into steps", "implementation plan across repos".
---

# prd-plan — the step DAG

**Claude authors** (agent A); **one reviewer** (agent B) checks step quality and EDD fidelity. Two
mechanical gates run BEFORE the reviewer: `plan-graph --strict` (the DAG: one repo per step, known
dependencies, no cycle, declared shared files) and `prd-trace --check plan` (every story AC
delivered, every contract item implemented in its owner repo, consumers depend on owners). A step is
the unit of implementation: one repo, one reviewable commit, repo green afterwards.

## Preconditions

- **Resolve the config** — never read `agora.json` directly:
  ```
  resolve-config --feature-dir docs/agora/<feature> --stage plan --validate --explain --dispatch
  ```
  `--validate` exit 4 → stop.
- **Suite check:** `suite` must be `prd`. **Stage check:** `stage` must be `plan` (set when the EDD
  was signed off).
- The deep scouts from the EDD stage exist (`outputs/scouts/edd/`); the author copies their patterns
  and commands.

## Project context (injected)

`build-context --rules-dir <project_rules_dir>`: the **author** gets `--codebase-scan` plus `--repo
<label>` for every repo (the per-repo rules decide file layout and test commands); the **reviewer**
gets `--standards` plus `--repo <label>` for every repo.

## Roles — lean orchestrator + dispatched Claude subagents

- **Orchestrator = the in-session Claude**, kept **lean**: it builds briefs with `brief`,
  **dispatches Claude subagents** for the author (A) and the reviewer (B), runs both mechanical gates
  itself, reads **receipts** and the **ledger** summary, asks the user, routes upstream defects
  through `amend`, and owns convergence and `agora.json.stage`. It holds **paths + summaries, not
  full drafts or reviews**.
- Workers run in the mode `--dispatch` reports. They cannot ask the user.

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
1. DERIVE      author → outputs/plan/step-0..N.md + plan.md (+ round-NN/changes.md)
               (briefs/author.md + prompts/author.md). The orchestrator copies outputs/plan/ into
               round-NN/draft/ (the next round's delta is `diff -ru` of the two folders).
2. MECHANICAL  labels = the comma-separated repo labels (the command is in "Brief slots")
               plan-graph --plans-dir docs/agora/<feature>/outputs/plan --strict --repos "$labels"
               prd-trace  --feature-dir docs/agora/<feature> --check plan
               either exits non-zero → the report lines go verbatim into {MECHANICAL} → back to 1
               (no review this round; it still counts toward max_rounds). When both pass, put the
               plan-graph waves into {WAVES} for the author's plan.md.
3. UPSTREAM    `## Upstream defects` in changes.md → `amend` on edd.md (or a story); a scope-change
               needs the user's sign-off. `## Questions for the user` → ask, record in inputs/plan.md.
4. REVIEW      reviewer B (briefs/review.md + prompts/review.md; EDD, stories and scouts in
               {REFERENCES}) → history/plan/round-NN/review_b.md
5. TRIAGE      ledger --stage-dir history/plan ingest --round N
               ├─ exit 4 → the user decides; record it; continue
               ├─ open gating findings → 1 with ledger packet --for author
               └─ GATE: pass, both gates clean → 6
6. CONVERGE    show the user the waves, the story → steps map and the `prd-trace --matrix` table ·
               reviewer-stats · YOUR SIGN-OFF → stage = implement
```

## Brief slots

Build every brief with `brief` (`--prepend` the role's `prompts/*.md`, then the `build-context` output; `--out history/plan/round-NN/brief_<role>.md`). The repo labels for `--repos` and `{REPOS}`:
`resolve-config --feature-dir docs/agora/<f> | python3 -c "import json,sys;print(','.join(r['label'] for r in json.load(sys.stdin)['repos']))"`.

| Template · slot | Value |
|---|---|
| `author.md` · `{FEATURE_DIR}` `{ROUND}` | the feature dir · N |
| `author.md` · `{EDD_PATH}` `{STORIES_DIR}` · `{SCOUT_PATHS}` | `outputs/edd.md` · `outputs/stories/` · every `outputs/scouts/edd/scout_<label>.md` |
| `author.md` · `{REPOS}` · `{NOTES_PATH}` | the comma-separated labels · `inputs/plan.md` |
| `author.md` · `{MECHANICAL}` | the `plan-graph --strict` / `prd-trace --check plan` lines of the last bounce, or `none` |
| `author.md` · `{WAVES}` | `none — the orchestrator writes ## Waves` (see below) |
| `author.md` · `{NEW_ANSWERS}` · `{OPEN_FINDINGS}` | new `## User Response — Round N` sections, or `none` · `ledger … packet --for author` (round 1: `none`) |
| `author.md` · `{PLAN_DIR}` · `{CHANGES_PATH}` | `outputs/plan/` · `history/plan/round-NN/changes.md` |
| `review.md` · `{REFERENCES}` | `outputs/edd.md`, `outputs/stories/`, the edd scout reports |
| `review.md` · `{REPOS}` | every repo |

**The `## Waves` section of `plan.md` is written by the orchestrator**, not the author: after both
gates pass, replace it with the `Waves` lines of `plan-graph --strict`. The reviewer then sees the
real waves in round 1.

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

- **Round** = one DERIVE → MECHANICAL → (REVIEW → TRIAGE) cycle; a round the gates bounce still
  counts. **`max_rounds`** caps it; at the cap, save the plan, list the open findings, stop.
- **Stagnation / escalation**: `ledger` exit 4 → stop and ask the user.
- **Converge** when both gates exit 0 and the ledger prints `GATE: pass` (0 open gating
  findings). Ask for explicit sign-off (approve / request changes). On approval set `agora.json`
  `"stage"` = `"implement"`.
- Changing the plan after sign-off: the user rolls `stage` back to `plan` explicitly, with the reason
  as a `## User Response — Round N` in `inputs/plan.md`. Steps already done keep their commits;
  `prd-state` keeps their status.

### Next step

After sign-off (`stage` is `implement`), print the exact next command (with the real feature name):
`/eureka:prd-implement <feature>` — it runs ONE step (the next ready one) and stops for your review.
Optionally add notes to `inputs/implement.md` first.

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

Slice the review from its `## Plan Review` heading; the last two lines must be `VERDICT:` and
`BLOCKERS:`. Missing anchors → re-run once; still malformed → keep the raw file, treat the round as
NEEDS REVISION, never as an approval.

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

<!-- shared:task-right-sizing -->
## Where a task or step boundary goes

Adapted from `superpowers:writing-plans`:

> A task is the smallest unit that carries its own test cycle and is worth a fresh reviewer's gate.

That gives a usable test for every boundary you are about to draw:

- **Fold in** setup, configuration, scaffolding and documentation — into the task whose deliverable
  needs them. They are not tasks. A task that only adds a config key has nothing to review.
- **Split only** where a reviewer could meaningfully **reject one and approve its neighbour**. If
  rejecting the first forces rejecting the second, they are one task.
- **Every task ends with an independently testable deliverable.** If you cannot name the command that
  proves it works, the boundary is in the wrong place.

Within a task, each step is **one action with a checkable result**. The shape superpowers uses, and
the one that pairs with the test-first rule:

```
write the failing test → run it, watch it fail → write the minimum code →
run the tests, watch them pass → commit
```

A step like "implement the feature" is not a step. Neither is "add tests" — those are a task's worth
of work with no checkpoint inside it.

**This is a different question from file-disjointness.** `plan-graph` answers whether two tasks can
run concurrently; it says nothing about whether a boundary is worth having. A plan can be perfectly
disjoint and still be cut in the wrong places.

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

- `outputs/plan/plan.md`, `outputs/plan/step-N.md` — the deliverables.
- `history/plan/round-NN/` — write-once · `history/plan/ledger.json`.
