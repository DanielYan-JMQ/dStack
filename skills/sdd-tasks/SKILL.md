---
name: sdd-tasks
description: Use to run the SDD tasks stage after design.md is approved — derive self-contained implementation task files (outputs/tasks/task-N.md) from the approved design, checked mechanically with plan-graph and by one configurable reviewer, then user-gated. Invoked as /eureka:sdd-tasks. Triggers on "sdd tasks", "derive the tasks", "break the design into tasks".
---

# sdd-tasks — the tasks loop (Claude derives, one reviewer checks, plan-graph gates mechanically)

A new stage in the spec-driven (SDD v2) suite — v1's `tech-design` folds task derivation directly into
its `implementation_plans/`, but SDD splits it out into its own gated stage so the task set gets
independent review and an explicit user sign-off before implementation starts. **Claude is the author
(agent A)**; a single configurable model (**agent B**, resolved via the config cascade) is the
independent reviewer, invoked by CLI via the shared runner (`run-model.sh`, on PATH from the plugin's
`bin/`). Turns the **approved** `outputs/design.md` + `outputs/spec.md` into a set of self-contained
`outputs/tasks/task-N.md` files, checked mechanically by `bin/plan-graph` before either model reviews
them.

## Preconditions

- Run inside a feature scaffolded by `/eureka:sdd-init` whose `outputs/design.md` exists **and** the
  design stage converged — `agora.json` "stage" is `"tasks"` — produced by `/eureka:sdd-design`.
- **Resolve the config with `resolve-config`** (on PATH from the plugin's `bin/`) — never read
  `agora.json` directly. Values cascade **task → project → skill default**:

  ```
  resolve-config --feature-dir docs/agora/<feature> --validate --explain
  ```

  An empty key (`""` / `[]` / `null` / absent) in the feature's `agora.json` **inherits** from
  `docs/agora/agora.project.json`, then from the plugin's built-in default. Show the user the
  `--explain` table on the first round so the models in play are never a surprise.
  - **`agent_a_cmd`** (author) — MUST resolve to a Claude variant. `--validate` enforces this and
    exits 4 naming the offending level; on failure **STOP with an error** ("agent A must be a Claude
    variant"). By default `claude` means the in-session Claude authors directly; a different Claude
    account/version is invoked via `run-model.sh --require-claude`.
  - **`agent_b_cmd`** (the single reviewer) — any preset. Unlike the design stage's B/C pair, the
    tasks stage has one reviewer only.
  - `project_dir` (the codebase to reference; empty = repo root), `project_rules_dir`, `max_rounds` —
    resolved the same way.
- **Suite check:** the resolved config must show `"suite": "sdd"`. If it does not, STOP: this feature
  belongs to the v1 story-based suite, which has **no tasks stage** — its tech-design stage's
  implementation plans (`outputs/implementation_plans/`) serve the same role; use `/eureka:tech-design`
  instead.

## Context injected to A (source-of-truth grounding)

- The **approved** `outputs/design.md` and `outputs/spec.md` — the two sources of truth every task
  must trace to. Never the raw ask in `inputs/requirements.md` or `inputs/design.md`: by the time this
  stage runs, both upstream stages have already converged and been signed off, and re-deriving from
  the raw notes is how a task quietly drifts from what the user actually approved.
- `inputs/tasks.md` — THIS stage's own supplementary notes and the record of `## User Response —
  Round N` answers gathered mid-loop. This is not the pre-approval raw ask; it starts empty and only
  ever holds what the user says to the tasks stage itself.
- The **codebase** at `project_dir` — read existing files before naming reuse targets or DB columns;
  every class/table/service a task references must actually exist.
- If deriving a task exposes a **design.md/spec.md defect** (a table that doesn't exist, an FR the
  design never addressed), that is not something to paper over in the task file — see **Amending an
  approved upstream artifact** below.

## Project context (injected)

Build each worker's context slice with `build-context --rules-dir <project_rules_dir>` (default
`docs/agora/context`, from `/eureka:setup`; on PATH from the plugin's `bin/`):
- **author subagent** → `--codebase-scan --discovery-menu` (the Codebase Scan Guide inlined, plus a
  `discovery/` index it reads on demand — the same slice the design stage's author gets)
- **reviewer subagent** → `--codebase-scan`
Pass the output into that worker's prompt. If the dir is absent, `build-context` prints nothing — proceed without it.

## Roles — lean orchestrator + dispatched Claude subagents

- **Orchestrator = the in-session Claude** running this skill, kept **lean**. It resolves `agora.json`;
  builds each worker's exact **context slice** (via `build-context`); **dispatches Claude subagents**
  for the **author (agent A)** and the **reviewer (agent B)** (the Agent tool); runs the deterministic
  **MECHANICAL CHECK** (`plan-graph`) itself, since it is not a model call and produces bounded,
  parseable output — no subagent needed for it; feeds any blockers it reports back to DERIVE; collects
  each subagent's short **summary/verdict**; decides convergence; and owns **user clarification** +
  advancing `agora.json.stage`. It holds **paths + summaries, not full drafts/reviews** (workers write
  content to files).
- **Each worker is a native Claude subagent** in isolated context (construct exactly what it needs —
  never your session history). Given its role model `agent_X_cmd`, the subagent:
  - **a Claude on the session account** → does the work **directly** (author / review with its own
    tools);
  - **codex / antigravity / a different Claude account** → runs
    `run-model.sh --preset <agent_X_cmd> --prompt-file <assembled>`, then **cleans + verifies** the
    output (strip CLI preamble; check every cited `file:line` against the real repo — models
    hallucinate). This replaces a separate orchestrator triage pass.
  - **writes its own artifact** — the author writes `outputs/tasks/task-*.md` directly (there is no
    separate draft copy: the task files themselves are both the working and the final deliverable),
    plus a `outputs/artifacts/tasks/changes.md` changes note (overwritten each round); the reviewer
    writes `outputs/artifacts/tasks/review.md` — plus the round's `history/tasks/round-NN/` snapshot,
    and returns a short summary/verdict.
- **Model per role**: pass each subagent its `agent_X_cmd`. A subagent that only *wraps* a CLI can run
  on a cheap Claude tier; a Claude-native author can be Opus.
- Worker subagents are non-interactive — they **cannot ask the user**; clarification stays with the
  orchestrator.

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

## The loop

```
design.md + spec.md + inputs/tasks.md ─▶ 1. LOAD → 2. DERIVE  author subagent writes outputs/tasks/task-*.md
                                    per prompts/author.md (never the orchestrator itself)
                                    │
                                    ▼
                          3. MECHANICAL CHECK  orchestrator runs
                             plan-graph --plans-dir docs/agora/<feature>/outputs/tasks --strict
                             unparseable Files tables and undeclared overlaps = blockers → 2. DERIVE
                                    │
                                    ▼
                          4. REVIEW  run-model.sh --preset <agent_b_cmd> (read-only)
                             ← prompts/review.md + the task files + design.md + spec.md + inputs/tasks.md
                             (from round 2: + the reviewer's own previous review + the author's
                             outputs/artifacts/tasks/changes.md note)
                             → outputs/artifacts/tasks/review.md
                                    │
                                    ▼
                          5. TRIAGE  verify findings against design/spec/codebase; classify
                             needs-user-input / valid blocker / clean (round caps + stagnation
                             guards as in the requirements stage; snapshots → history/tasks/round-NN/)
                                    │
                                    ▼
                          6. CONVERGE  reviewer APPROVED + plan-graph clean (--strict exit 0,
                             defined below) → STOP and ask the user to approve the task set
                             explicitly. Approval is part of convergence — the stage never sets
                             agora.json.stage = "implement" without it. On sign-off: stage =
                             "implement". Done.
```

- **MECHANICAL CHECK is a pre-filter, not a formality**: `plan-graph --plans-dir
  docs/agora/<feature>/outputs/tasks --strict` runs on **every** round before the reviewer is ever
  invoked. **"Clean" is defined precisely as `--strict` exiting 0.** Nonzero (exit 3) means the report
  itself names the blockers — each shared file it marks UNDECLARED (a file two-plus tasks touch but at
  least one omits from its own `**Not in this task:**` field) and each task it marks UNDERSPECIFIED (no
  parsed `Files to Create / Modify` rows) — which the orchestrator forwards verbatim to DERIVE. The
  round does not reach REVIEW, and no reviewer call is spent on structurally broken or undeclared
  output.
- **TRIAGE branches** (mirroring the requirements/design stages):
  - a **valid blocker** (from the reviewer, or forwarded verbatim from `plan-graph`) → back to DERIVE;
  - **needs user input** — if the root cause is a **design/spec defect** (the common case: this is
    exactly where design/spec errors surface — see Amending below), record it against
    `design.md`/`spec.md` via `amend` and get the user's sign-off there before resuming DERIVE; if it
    is a genuine task-derivation judgment call the design is silent on but doesn't contradict, ask the
    user directly (AskUserQuestion or equivalent), record the decision inline in the affected task's
    Distilled Context, then resume DERIVE;
  - reviewer **APPROVED** and `plan-graph --strict` clean (exit 0, defined above) → CONVERGE.
- Each round → `history/tasks/round-NN/` snapshot (the task files as derived + the review + the
  triage decision).

## Prompts (bundled — self-contained)

Found via this skill's base directory (provided when the skill is invoked), so nothing depends on the
agora repo:
- `prompts/author.md` — the author (agent A) rules: the `outputs/tasks/task-N.md` format
  (`**Satisfies:**`, `**Flags:**`, `#### Distilled Context`, `#### Files to Create / Modify`,
  `#### Hand-off to Next Task`, …), the `task-0.md` pre-check rules, and ordering/shared-file
  guidance. Unlike the requirements stage there is no separate standard document — the format is
  fully specified in `author.md` itself.
- `prompts/review.md` — the reviewer (agent B) six-item rubric (derivation fidelity,
  self-containedness, FR coverage, format, ordering & hand-offs, task-0 discipline) + the stdout
  output format (`## Tasks Review`, ending with parseable `VERDICT:` / `BLOCKERS:` lines).

## Outputs

Each worker subagent **writes its own artifact** (`outputs/tasks/task-*.md`, `review.md`) and the
round's `history/` snapshot, then returns a short summary/verdict. A subagent that wraps a read-only
CLI (`codex --sandbox read-only`, `agy --mode plan`) captures the CLI's stdout, cleans + verifies it,
and writes the artifact itself. The orchestrator's only other write is running `plan-graph` and
reading its output — it persists nothing beyond `agora.json`/stage; it works from the summaries +
paths.

## Convergence & guards

- **Round** = one DERIVE → MECHANICAL CHECK → (REVIEW → TRIAGE, when the check is clean) cycle. A
  round that MECHANICAL CHECK bounces straight back to DERIVE without ever reaching REVIEW **still
  counts** toward `max_rounds` — otherwise a broken Files table could loop the mechanical gate forever
  without ever tripping the cap.
- **`max_rounds`** (resolved via the cascade): hard cap. On reaching it without convergence, save the
  current `outputs/tasks/*.md`, append a short "no full agreement after N rounds — open issues: …"
  note, and **stop + report**.
- **Stagnation**: if across **2 consecutive rounds** the combined blocker count (`plan-graph`'s
  unparseable-table / undeclared-overlap findings **plus** the reviewer's Blockers) does not
  net-decrease, **stop + report** — don't spin.
- **Converge** when `plan-graph --plans-dir docs/agora/<feature>/outputs/tasks --strict` exits **0**
  (clean — no undeclared overlaps, no underspecified tasks), **and** the reviewer returns `VERDICT:
  APPROVED` (`BLOCKERS: 0`), **and** there are no open Questions for user. Then STOP and ask the
  user to approve the task set explicitly (AskUserQuestion or equivalent) — approval is part of
  convergence, and the stage **never** sets `agora.json.stage = "implement"` without it. Reviewer
  approval alone, or the user simply invoking `/eureka:sdd-implement`, is not a sign-off. On
  sign-off, set `agora.json` `"stage"` = `"implement"`. Done.
  (Revising the task set AFTER sign-off cannot be a silent re-run — the Stage check above would
  rightly refuse it. Two legitimate routes back in: **(1)** a design/spec amendment whose `--impact`
  names the task set — after recording it, the user explicitly rolls back `stage = "tasks"` and this
  stage re-derives; **(2)** a pure task-level change with no design impact — same explicit
  user-approved rollback, with the reason recorded as a `## User Response — Round N` in
  `inputs/tasks.md`. In both cases DERIVE reads what is already on disk in `outputs/tasks/` and
  revises it, and the revised set goes through review + sign-off again. If implementation already
  landed some tasks, say so — the user decides whether the landed work needs rework.)

### Next step

When `plan-graph --strict` is clean, the reviewer approves, and the user signs off on the task
set (setting `agora.json.stage` = `implement`), tell the user the exact next command (with the
real feature name): `/eureka:sdd-implement <feature>` — optionally fill `inputs/implement.md`
first.

<!-- shared:amend-path-sdd -->
## Amending an approved upstream artifact

A later stage regularly **disproves** something an earlier, already-approved artifact asserted — the
codebase scan shows an AC's premise is false, or upstream shipped something that needs a new FR.
This is the normal case, not an exception. Do **not** hand-edit the approved artifact (that destroys
the record of what the reviewers approved) and do **not** proceed on a spec you know is wrong.

Use **`amend`** (on PATH from the plugin's `bin/`). It appends to the artifact's `## Amendments`
section and marks the superseded text in place, leaving the approved body intact. `--artifact`
takes whichever approved artifact is wrong — `outputs/spec.md` or `outputs/design.md`:

```
amend --artifact outputs/spec.md --title "<what is wrong>" \
      --class correction|scope-change --raised-by "<this stage/task>" \
      --supersedes "<verbatim text being replaced>" --change "<what is true instead>" \
      --evidence "<file:line>" --impact "<downstream artifacts now stale>"
```

- **`correction`** — the artifact stated something factually wrong about the codebase. Requires
  `--evidence` (the `file:line` that disproves it). Apply it and tell the user.
- **`scope-change`** — required *behaviour* changes (an AC, a new FR, a scope boundary). That is
  the product owner's decision, not yours: `amend` **refuses** it without `--approved-by`. Ask the
  user, then record their sign-off.

Then **propagate**: state explicitly what you did about every artifact listed in `--impact`. A scope
change usually needs the affected stage re-run rather than a task patched by hand.

## Reviewer-output hygiene

The reviewer runs read-only; its raw stdout may carry CLI preamble. Before saving:
- **Slice** the review from its `## Tasks Review` heading to the end; drop anything before it.
- Read the trailing `VERDICT:` / `BLOCKERS:` lines for the decision + count.
- If those anchors are **missing** (reviewer ignored the format), do NOT silently treat it as approved:
  re-run the reviewer once reminding it to follow the format; if still malformed, save the raw output,
  treat the round as **NEEDS REVISION**, and surface it.
- Save the cleaned review to `outputs/artifacts/tasks/review.md`; keep the raw in the round's
  `history/tasks/round-NN/` snapshot.

**Verdicts.** `APPROVED` / `NEEDS REVISION` / `NEEDS USER INPUT`. On `NEEDS USER INPUT`, do **not**
spend a revision round on DERIVE: collect the reviewer's `### Questions for user`, route through the
TRIAGE branch above (amend if it is a design/spec defect; ask the user directly otherwise), persist
the decision as a `## User Response — Round N` entry in `inputs/tasks.md`, then resume DERIVE.
- **Proof levels.** A P0, P1 or blocker with no `Proof: L<n>`: re-run that reviewer once, reminding it of
  the "Proof level" block. Still missing: count the finding (fail closed) and say so in the round
  summary. A P1 or blocker at L1–L2 is a lead: it does not block, and goes to the follow-ups at sign-off.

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

- `outputs/tasks/task-N.md` — the deliverable (one `task-0.md` pre-check + `task-1.md` … `task-N.md`
  vertical slices).
- `outputs/artifacts/tasks/{review.md,changes.md}` — working memory (overwritten each round).
- `history/tasks/round-NN/` — permanent per-round snapshots.

## TODO — owner input pending

- **Memory** — cross-run memory (deferred suite-wide).
