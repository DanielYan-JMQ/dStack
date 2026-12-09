---
name: sdd-implement
description: Use to run the SDD implementation stage for a feature with outputs/tasks/ — Claude implements each task as real code in the target repo, with two configurable reviewers (B + C) checking the diff. Invoked as /eureka:sdd-implement. Triggers on "sdd implement", "implement the tasks", "run the implementation stage for <feature>".
---

# sdd-implement — the implementation loop (A implements, B + C review)

The implementation stage of the spec-driven (SDD v2) suite. **Claude is the implementer (agent A)** and writes real
code into the target repo; two configurable reviewers (**B** and **C**) review the diff via `run-model.sh`
(read-only). Iterates per task until both reviewers approve. **Never commits** — you
review the diff and commit yourself.

## Preconditions

- Run inside a feature whose `outputs/tasks/task-N.md` files exist (produced by `/eureka:sdd-tasks`).
- **Resolve the config with `resolve-config`** (on PATH from the plugin's `bin/`) — never read
  `agora.json` directly. Values cascade **task → project → skill default**; an empty key inherits:

  ```
  resolve-config --feature-dir docs/agora/<feature> --validate --explain
  ```

  - **`agent_a_cmd`** (implementer) — MUST resolve to a Claude variant; `--validate` enforces it
    (exit 4), else STOP with an error.
  - **`agent_b_cmd`** (reviewer B), **`agent_c_cmd`** (reviewer C) — both read-only; instructed NOT
    to write to the repo. If a reviewer is unavailable, note it and let the round proceed on the
    other's feedback — but this never shrinks the gate: a task converges only when BOTH reviewers
    approve the final diff. A reviewer that stays unavailable means the task cannot converge —
    stop + report; the remedy is to fix or swap that reviewer's preset (`agent_b_cmd`/`agent_c_cmd`,
    via the config cascade) and re-run the round. User sign-off is an additional gate, never a
    substitute for a missing reviewer.
  - **`project_dir`** — the repo to edit (empty = current git repo root). **`git_base_ref`** — base
    ref for computing the review diff. `project_rules_dir` — coding standards to honor.
    `max_rounds` — the per-task round cap.
- Optional arg: `--only-tasks N[,M]` to run specific task(s); default = **all code tasks (1..N) in
  order — `Task 0` is excluded**, because it is a pre-check, not an implementation target (see below).
  `--only-tasks 0` re-runs the pre-check on its own.
- **Remediation tasks** (`task-fix-NN.md`, emitted by `/eureka:sdd-verify` when
  it exits with open P0/P1) run through this same loop: `--only-tasks fix-NN`. They are never part of
  the default set — run them only when asked. Each task names the finding it closes; after the task
  lands and both reviewers approve, tell the user to re-run `/eureka:sdd-verify` to confirm the findings
  are actually closed. Set `agora.json.stage = verify` rather than advancing past it.
- **Suite check:** the resolved config must show `"suite": "sdd"`. If it does not, STOP: this feature
  belongs to the v1 story-based suite — use `/eureka:implement` instead.
- **Stage check:** the resolved `"stage"` must be `"implement"` — task files merely existing is NOT
  enough: drafts sit on disk before the tasks stage's user sign-off, and only that sign-off advances
  the stage. The remediation cycle preserves this invariant: `/eureka:sdd-verify-fix` sets
  `stage = "implement"` when it composes `task-fix-NN.md`, so fix runs also start at `"implement"`.
  If stage is `"verify"` and you were asked to run fix tasks, run `/eureka:sdd-verify-fix` first.

## Project context (injected)

Build the context slice with `build-context --rules-dir <project_rules_dir> --standards` (default
`docs/agora/context`; on PATH) — concise standards inlined; `discovery/` is NOT injected here (kept lean).
Pass it into the implementer + both reviewer prompts. If the dir is absent, `build-context` prints nothing.

## Multi-repo working set

Working set = `agora.json.repos` if non-empty (each `{label, path, base_ref}`; **`repos[0]` is primary** —
the repo holding `docs/agora/`), else the single repo `{path: project_dir or repo-root, base_ref: git_base_ref}`.
Read the working set from `resolve-config`'s output — it is already **normalised**: a repo entry with an
empty/missing `base_ref` has been filled from the resolved `git_base_ref` (which itself cascades
task → project → built-in default, so set the project's base branch once in `agora.project.json`).
- The implementer edits across **all** repos. Inside the implementer subagent: a session-account Claude
  edits any path directly; a CLI-wrapped write-model gets each repo via `run-model.sh --add-dir <path>`
  (claude/agy write presets).
- The review diff is computed **per repo** with `plan-diff` (on PATH), labeled by repo, and the combined
  diff is inlined into the reviewer prompts — read-only reviewers need no cross-repo filesystem access.
  Use **per-task scoping**, not a cumulative `git diff <base_ref>`: see "Per-task diffs" below.
- `implementation_notes_final.md` records per-repo outcomes.

## Roles — lean orchestrator + dispatched Claude subagents

- **Orchestrator = the in-session Claude** running this skill, kept **lean**. Per task it: builds the
  context slice + the labeled per-repo diff, **dispatches Claude subagents** for the **implementer (agent A)**
  and **reviewers B + C** (B/C in parallel), collects short **summaries/verdicts + scores**, enforces the
  convergence/guards, and advances `agora.json.stage` after the last task. It holds **paths + summaries**, not full reviews.
- **Each worker is a native Claude subagent** in isolated context. Given its role model `agent_X_cmd`:
  - the **implementer**, when `agent_a_cmd` is a Claude on the session account, **edits the code across
    the working set directly** with its own tools; for any other model (a different Claude
    account/version) it runs `run-model.sh --preset <agent_a_cmd>` (a write preset), which edits the repos.
  - a **reviewer** (codex / antigravity / …) runs `run-model.sh --preset <agent_X_cmd> --prompt-file
    <assembled>` (read-only), then **cleans + verifies** the findings (strip preamble; check every cited
    `file:line` against the real code — models hallucinate).
  - **writes its own artifact**: the implementer overwrites `working_notes.md`; each reviewer writes
    `review_b.md` / `review_c.md`. Each snapshots to `history/` and returns a short summary/verdict.
- The implementer **never commits**. Worker subagents are non-interactive; clarification stays with the orchestrator.
- **Model per role**: a CLI-wrapping reviewer subagent can run on a cheap Claude tier.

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

## Standing requirements & brief templates

### The standing requirements file — `outputs/standing_requirements.md`

At stage start, if `docs/agora/<feature>/outputs/standing_requirements.md` does not exist,
seed it: the cross-cutting duties every task must honor, drawn from the project context and
the design — the formatter-baseline rule, doc-sync duties (e.g. regenerate swagger when
routes change), the canonical test commands. **Append** new standing duties as they surface
mid-run (a reviewer finding that reveals one, a ratified decision); never rewrite or trim.
Paste the file's full contents into the `{STANDING_REQUIREMENTS}` slot of **every**
implementer and micro-fix brief. PROJ-57's cycle-3 P1 was a doc-sync duty present in one brief
and silently dropped from the next — memory is not a carry-forward mechanism; this file is.

### Implementer brief template

Compose every implementer brief from this template. Fill every `{SLOT}`; if a slot has no
content, write `none` — never delete a slot line. The task text, implementer rules prompt,
and project-context block are appended after it, per the loop steps.

```text
You are the implementer for this feature.
Task: {PLAN_OR_TASK_PATH}
Working set (repos/paths you may touch): {REPO_WORKING_SET}
Prior review to resolve this round: {PRIOR_REVIEW_PATH}
Ratified decisions & intentional deviations (do NOT re-flag or undo): {RATIFIED_AND_DEVIATIONS}
Standing requirements (every item applies to you):
{STANDING_REQUIREMENTS}
Verification commands (run before finishing, report command + result): {VERIFY_COMMANDS}
```

## Pre-check (Task 0) — before the loop, not part of it

`Task 0` is a **prerequisites / manual-infra checklist** (the tasks-stage author writes it with no code
tasks). It is **never dispatched to the implementer** and never counts as a task round:

1. Read `task-0.md` and turn each item into a concrete check.
2. Verify what is verifiable from the repos and the environment (config keys present, migration state,
   dependency installed, third-party account/credential reachable). Do **not** create or change anything.
3. Report each item as **met / unmet / cannot verify (needs a human)**.
4. If anything is unmet or unverifiable, **surface it and stop** — ask whether to proceed anyway. These
   are prerequisites: implementing on top of an unmet one produces work that cannot run.
5. No reviewers, no `working_notes.md`, no round counter. Record the outcome in
   `implementation_notes_final.md` under a "Pre-check (Task 0)" heading.

## Task sequencing & concurrency (run this before the loop)

Slicing tasks by FR group/capability (see `/eureka:sdd-tasks`) says nothing about **files**. Tasks that
edit the same file cannot be worked independently: the earlier implementer gets forced to pull work
forward (in a real run, four of five tasks edited one Blade template, and task 1 had to implement part
of task 2 — which then had no code left to write). The tasks declare their own files, so compute this
instead of guessing:

```
plan-graph --plans-dir docs/agora/<feature>/outputs/tasks
```

Act on the output:
- **Concurrency groups** — tasks within a group are file-disjoint and MAY be implemented in parallel
  (dispatch their implementer subagents concurrently). Run groups in order.
  **File-disjoint is necessary, not sufficient.** Implementers run tests, and tests that share external
  mutable state will corrupt each other run concurrently — a real run's tasks 1+2 were file-disjoint
  but both ran RefreshDatabase suites against the one Sail testing DB, so they had to run sequentially.
  Before parallel dispatch, check what the tests touch (database, ports, containers, fixtures on disk);
  parallelise only when each worker's external state is isolated, and default to sequential when
  unsure — the saving is minutes, the failure is a corrupted run.
- **Overlapping tasks** — must run in authored order, never concurrently. Two implementers editing one
  file concurrently will clobber each other; nothing here merges.
- **Pull-forward risk** (a file owned by 3+ tasks) — tell each implementer which later tasks share the
  file, so pulled-forward work is minimal and recorded rather than accidental.
- A task whose Files table did not parse is **underspecified**; say so — its overlap is unknown, so
  treat it as overlapping everything and run it alone.

## Per-task diffs — scope each review to the task under review

With `no_commit`, every landed task's changes accumulate in the working tree, so a cumulative
`git diff <base_ref>` while reviewing task 3 also shows tasks 1, 2 and 4. In a real run a reviewer
flagged an already-approved later task's code as scope creep in an earlier task's review. Also, the
implementer never runs `git add`, so files it **creates** are untracked and a plain `git diff` cannot
see them at all — whole controllers and test files can go unreviewed.

`plan-diff` (on PATH) handles both:

```
# BEFORE dispatching the implementer for task N, in each repo:
plan-diff --repo <path> --mark > history/implement/task-N/marker.json

# building the review prompt for task N, in each repo:
plan-diff --repo <path> --since history/implement/task-N/marker.json --label <repo-label>
```

- Take the marker **before** the implementer runs; a marker taken afterwards scopes the task to nothing.
- Re-use the **same** marker for every review round of that task — do not re-mark between rounds, or the
  revisions made in response to blockers drop out of the diff.
- Untracked files are included automatically and `.gitignore` is honoured.
- **Always tell the reviewers which tasks have already landed** (see the loop's REVIEW step). Scoping the
  diff prevents most false positives; naming the landed tasks handles the rest, since the task under
  review still sits on top of their code.

## The loop (per code task)

```
for each code task N (1..N — Task 0 is handled above, not here):
   1. LOAD    task-N + spec.md + design.md + `git log`/diff of project_dir
              + inputs/implement.md (supplementary notes) + outputs/artifacts/implement/task-N/working_notes.md
              │
              ▼
   2. IMPLEMENT  the **implementer subagent** the orchestrator dispatches edits real code across the
              working set per task-N (+ tests) — never the orchestrator itself. Compose its brief from
              the Implementer brief template above, then append task-N's text, `prompts/implementer.md`,
              and the project-context block. Inside that subagent: a session-account Claude edits
              directly; any other model runs `run-model.sh --preset <agent_a_cmd>` (a write preset).
              See Roles. Do NOT commit.
              Overwrite outputs/artifacts/implement/task-N/working_notes.md with a 20–30 line state
              snapshot (done / partial / failed approaches / open items / decisions).
              │
              ▼
   3. REVIEW  run BOTH reviewers read-only on the **per-task** diff (`plan-diff --since <marker>` per
              repo — NOT a cumulative diff; see "Per-task diffs"). Always append the list of tasks that
              have already landed ("Tasks 1-2 are landed and approved; their code is in the tree but
              outside this diff"). From round 2 on, also append **that reviewer's own previous review for
              this task** — both prompts carry prior unresolved blockers at their original severity,
              which is unenforceable without it:
              Always append the implementer's working_notes.md for this task — B's pulled-forward and
              formatter-mandated carve-outs are defined over what the implementer RECORDED, and a
              reviewer that cannot see the record cannot apply them:
              • run-model.sh --preset <agent_b_cmd> ← prompts/review_b.md (+ working_notes.md + B's prior review)  → artifacts/implement/task-N/review_b.md
              • run-model.sh --preset <agent_c_cmd> ← prompts/review_c.md (+ working_notes.md + C's prior review)  → artifacts/implement/task-N/review_c.md
              │
              ▼
   4. SCORE + TRIAGE  weighted blocker score (P0=100, P1=10, P2=1) across both reviews; Claude VERIFIES
              each finding against the real code first. Resolve P0 → P1 → P2.
              ├─ both approve ─────────────▶ task N done → next task
              ├─ valid blocker(s) remain ──▶ 2. IMPLEMENT (revise)
              └─ guards: STOP the task on P0 unresolved for 2 rounds, or score stagnation for 3 rounds,
                 or round cap — and report.
              each round → history/implement/task-N/round-NN/ snapshot.

after all selected tasks: write outputs/implementation_notes_final.md (per-task outcome; any no-agreement
tasks and their open issues). Set agora.json "stage" = "verify". Do NOT commit.
```

## Outputs

Only the **implementer** subagent writes to `project_dir` (never commits) + overwrites `working_notes.md`.
Reviewer subagents are read-only on the code but **write their own** `review_b.md` / `review_c.md` (a
CLI-wrapping reviewer captures its stdout, cleans + verifies it, and writes the file). Each worker snapshots
to `history/` and returns a summary/verdict; the orchestrator persists nothing else.

## Convergence & guards (per task)

- **Round** = one IMPLEMENT → REVIEW (B + C) → SCORE/TRIAGE cycle for the current task.
- **Weighted score** = 100·(#P0) + 10·(#P1) + 1·(#P2), summed across B + C for the task. Count a P1
  marked `(needs proof)` (L1–L2) too: a lead that a reviewer later shows at L3 must not look like a
  new blocker, so stagnation is measured on all of them.
- **`max_rounds`** (resolved via the cascade): hard cap per task. On reaching it without both
  approving, record the task as "no agreement — open issues" in `implementation_notes_final.md` and move
  to the next task (the code stays for you to review).
- **P0 fast-path**: if the same P0 persists for **2 consecutive rounds**, stop that task and report.
- **Stagnation**: if the weighted score does not improve for **3 consecutive rounds**, stop that task and report.
- **Converge (task)** when **both reviewers approve** (zero P0 and zero P1 at L3 or higher each — `BLOCKERS:`
  counts only those; `(needs proof)` leads go to the follow-ups, per "Answering a reviewer"; open `[P2]`s may remain and are recorded per task in `implementation_notes_final.md` as
  follow-ups). Then the next task. Score is informational — approval by both is the gate. **Never commit.**

### Next step

Once every selected task converges, `implementation_notes_final.md` is written, and
`agora.json.stage` is set to `verify`, tell the user the exact next command (with the real feature
name): `/eureka:sdd-verify <feature>` — optionally add focus areas to `inputs/verify.md` first.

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

B and C run read-only; strip CLI preamble: **slice** each review from its `## Implementation Review`
heading, read the trailing `VERDICT:` / `BLOCKERS:` lines (+ each blocker's `P0/P1/P2` tag) for the
verdict, score, and count; if the anchors are missing re-run that reviewer once (else save raw + treat as
NEEDS REVISION — never silent-approve). Save cleaned `review_b.md` / `review_c.md` per task; keep raw in `history/`.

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

- Code changes in `project_dir` (uncommitted).
- `outputs/implementation_notes_final.md` — per-task outcomes.
- `outputs/artifacts/implement/task-N/{working_notes.md,review_b.md,review_c.md}` — working memory.
- `history/implement/task-N/round-NN/` — permanent per-round snapshots.

## TODO — owner input pending

- **Scoring / guards** — confirm weights, stagnation window, P0 fast-path, round cap.
- **Worktree isolation** — whether to isolate each task in a git worktree (the diff basis itself is
  now handled by `plan-diff --mark/--since`).
- **Memory** — cross-run memory (deferred suite-wide); `working_notes.md` is the per-task scratchpad for now.
