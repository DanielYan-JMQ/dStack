---
name: prd-edd
description: Use to run the prd-suite EDD (engineering design) stage after the stories are signed off — Claude writes outputs/edd.md grounded in every repo (deep per-repo scouts), with a machine-checked cross-repo contract (API-N / DM-N / EV-N / CFG-N with owner and consumers), reviewed by B (codebase grounding) and C (story coverage + contract consistency), then user-gated; Confluence publishing is a separate /eureka:prd-publish step. Invoked as /eureka:prd-edd. Triggers on "agora prd edd", "write the EDD", "tech design for the PRD", "design across backend and frontend".
---

# prd-edd — the engineering design across repos

**Claude authors** (agent A); **reviewer B** checks the design against the real code of every repo;
**reviewer C** checks that every story AC is delivered and that the cross-repo contract is complete
and consistent from both sides. **Deep scouts** (one per repo) find the exact patterns to imitate
before the author writes. No implementation plan here — `/eureka:prd-plan` derives the steps.

## Preconditions

- **Resolve the config** — never read `agora.json` directly:
  ```
  resolve-config --feature-dir docs/agora/<feature> --stage edd --validate --explain --dispatch
  ```
  `--validate` exit 4 → stop. If B and C resolve to the same preset, say so (diversity is the point).
- **Suite check:** `suite` must be `prd`. **Stage check:** `stage` must be `edd` (set when the stories
  were signed off). If it is `stories`, finish `/eureka:prd-stories` first.
- The session can read every repo in `repos`.

## Project context (injected)

Before composing, run `context-audit --rules-dir <project_rules_dir> --repo <path>` for each repo
(exit 2 = no library; skip). Pass every flagged claim to the author in `{AUDIT_FLAGS}`.
**Do not cite flagged claims** — a wrong line count or a dead path in the context library becomes a reviewer round.
Then `build-context --rules-dir <project_rules_dir>`:
- **deep scout for repo X** → `--codebase-scan --repo X --discovery-menu`
- **author** → `--codebase-scan --discovery-menu` plus `--repo <label>` for every repo
- **reviewer B** → `--codebase-scan` plus `--repo <label>` for every repo · **reviewer C** → `--codebase-scan`

## Roles — lean orchestrator + dispatched Claude subagents

- **Orchestrator = the in-session Claude**, kept **lean**: it builds briefs with `brief`,
  **dispatches Claude subagents** for the deep scouts (parallel), the author (A) and reviewers B and C
  (parallel), runs the mechanical checks itself, reads **receipts** and the **ledger** summary, asks
  the user, routes upstream defects through `amend`, and owns convergence and `agora.json.stage`. It
  holds **paths + summaries, not full drafts or reviews**.
- Scouts are native Claude subagents (sonnet tier is enough). Author and reviewers run in the mode
  `--dispatch` reports. Workers cannot ask the user.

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
1. SCOUT       round 1: one deep scout per repo, in parallel → outputs/scouts/edd/scout_<label>.md
               (briefs/scout.md + prompts/scout.md)
2. DRAFT       author → outputs/edd.md (+ round-NN/changes.md) (briefs/author.md + prompts/author.md
               + the EDD standard). The orchestrator copies edd.md → round-NN/draft.md.
3. UPSTREAM    changes.md has `## Upstream defects` → route each through `amend` on prd_final.md or
               the story file (a scope-change needs the user's sign-off); tell the author the outcome.
               `## Questions for the user` → ask (≤4 per AskUserQuestion, recommendation first),
               append the answers to inputs/edd.md as `## User Response — Round N`.
4. MECHANICAL  contract items parse: `contract-check --edd outputs/edd.md` (no --routes yet: the
               endpoints do not exist) must list every API-N the author wrote with a method and path;
               an API heading it cannot parse → back to 2. Also check that every contract item has an
               `**Owner:**` from the working set.
5. REVIEW      B ∥ C (briefs/review.md + prompts/review_<b|c>.md + the EDD standard) →
               history/edd/round-NN/review_b.md, review_c.md
6. TRIAGE      ledger --stage-dir history/edd ingest --round N
               ├─ exit 4 → the user decides; record it; continue
               ├─ open gating findings → 2 with ledger packet --for author
               └─ GATE: pass → 7
7. CONVERGE    reviewer-stats · show the user the contract summary (`contract-check --edd …`) and the
               rollout order · YOUR SIGN-OFF → stage = plan
```

## Brief slots

Build every brief with `brief` (`--prepend` the role's `prompts/*.md`, then the EDD standard (`../../modules/document/standards/edd/standard.md`, from this skill's directory: the doc module's central standards), then the `build-context` output; `--out history/edd/round-NN/brief_<role>.md`).

| Template · slot | Value |
|---|---|
| `scout.md` · `{REPO_LABEL}` `{REPO_PATH}` | one repo |
| `scout.md` · `{PRD_PATH}` `{STORIES_DIR}` · `{REFINE_SCOUT}` | `outputs/prd_final.md` · `outputs/stories/` · `outputs/scouts/refine/scout_<label>.md` |
| `scout.md` · `{FOCUS}` · `{OUTPUT_PATH}` | `none`, or the area a finding asked about · `outputs/scouts/edd/scout_<label>.md` |
| `author.md` · `{FEATURE_DIR}` `{ROUND}` · `{PRD_PATH}` `{STORIES_DIR}` | the feature dir · N · `outputs/prd_final.md` · `outputs/stories/` |
| `author.md` · `{SCOUT_PATHS}` · `{REPOS}` | every refine AND edd scout report · `<label> at <path>` for every repo |
| `author.md` · `{NOTES_PATH}` · `{AUDIT_FLAGS}` | `inputs/edd.md` · the `context-audit` finding lines, or `none` |
| `author.md` · `{NEW_ANSWERS}` · `{OPEN_FINDINGS}` | new `## User Response — Round N` sections, or `none` · `ledger … packet --for author` (round 1: `none`) |
| `author.md` · `{ARTIFACT_PATH}` · `{CHANGES_PATH}` | `outputs/edd.md` · `history/edd/round-NN/changes.md` |
| `review.md` · `{REFERENCES}` | `outputs/prd_final.md`, `outputs/stories/`, the edd scout reports |
| `review.md` · `{REPOS}` | every repo (both reviewers read code) |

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

- **Round** = one DRAFT → (MECHANICAL) → REVIEW → TRIAGE cycle. **`max_rounds`** caps it; at the cap,
  save the EDD, list the open findings, stop.
- **Stagnation / escalation**: `ledger` exit 4 → stop and ask the user.
- If a reviewer's model call keeps failing, the stage cannot converge on one reviewer: stop and ask
  the user to fix or swap that preset (`agent_b_cmd` / `agent_c_cmd`, or a `stages.edd` override).
- **Converge** when the ledger prints `GATE: pass` (0 open gating findings). Ask for explicit
  sign-off (approve / request changes). On approval set `agora.json` `"stage"` = `"plan"`.

### Next step

After sign-off (`stage` is `plan`), print the exact next commands (with the real feature name):
- To share the design: `/eureka:prd-publish <feature> edd` (a Confluence page; it asks first).
- Then: `/eureka:prd-plan <feature>` — optionally add notes to `inputs/plan.md` first.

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

Slice each review from its `## EDD Review` heading; the last two lines must be `VERDICT:` and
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

- `outputs/edd.md` — the deliverable · `outputs/scouts/edd/scout_<label>.md`.
- `history/edd/round-NN/` — write-once · `history/edd/ledger.json`.
