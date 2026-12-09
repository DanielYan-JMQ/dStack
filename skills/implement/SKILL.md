---
name: implement
description: DEPRECATED (v1 SDLC, retired). Do NOT use for new work — use /eureka:sdd-* for one repo, /eureka:prd-* for several repos or a PM PRD. Kept only to finish features already on the v1 suite (the v1 implementation loop). Invoke explicitly as /eureka:implement; no trigger phrases.
---

> [!warning] DEPRECATED — v1 SDLC is closed to new features
> This suite is retired. **New work uses `/eureka:sdd-*` (one repo) or `/eureka:prd-*` (several
> repos, a PM's PRD, or anything that needs publishing).** See the plugin README for the chooser.
>
> This skill is kept ONLY so features already part-way through v1 can be finished:
> run it explicitly by name, with the feature that is already on this suite. It no longer
> advertises trigger phrases, so it will not be selected automatically.
>
> To retire it completely once those features are done, delete this banner and the skill
> directory. To bring v1 back, restore the original `description:` line from git or the backup.


# implement — the implementation loop (A implements, B + C review)

Claude-native port of agora's `implement-sdlc`. **Claude is the implementer (agent A)** and writes real
code into the target repo; two configurable reviewers (**B** and **C**) review the diff via `run-model.sh`
(read-only). Iterates per implementation plan until both reviewers approve. **Never commits** — you
review the diff and commit yourself.

> **STATUS:** Implementer + reviewer prompts are written (`prompts/implementer.md`, `review_b.md`,
> `review_c.md`), including P0/P1/P2 scoring and the working-notes format. Still to validate live;
> see **TODO**.

## Preconditions

- Run inside a feature whose `outputs/implementation_plans/story-backend-implementation-plan-N.md`
  exist (produced by `/eureka:tech-design`).
- **Resolve the config with `resolve-config`** (on PATH from the plugin's `bin/`) — never read
  `agora.json` directly. Values cascade **task → project → skill default**; an empty key inherits:

  ```
  resolve-config --feature-dir docs/agora/<feature> --validate --explain
  ```

  - **`agent_a_cmd`** (implementer) — MUST resolve to a Claude variant; `--validate` enforces it
    (exit 4), else STOP with an error.
  - **`agent_b_cmd`** (reviewer B), **`agent_c_cmd`** (reviewer C) — both read-only; instructed NOT
    to write to the repo. If a reviewer is unavailable, note it and proceed with the other.
  - **`project_dir`** — the repo to edit (empty = current git repo root). **`git_base_ref`** — base
    ref for computing the review diff. `project_rules_dir` — coding standards to honor.
    `max_rounds` — the per-plan round cap.
- Optional arg: `--only-plans N[,M]` to run specific plan(s); default = **all code plans (1..N) in
  order — `Plan 0` is excluded**, because it is a pre-check, not an implementation target (see below).
  `--only-plans 0` re-runs the pre-check on its own.
- **Remediation plans** (`story-backend-implementation-plan-fix-NN.md`, emitted by `/eureka:verify` when
  it exits with open P0/P1) run through this same loop: `--only-plans fix-NN`. They are never part of
  the default set — run them only when asked. Each task names the finding it closes; after the plan
  lands and both reviewers approve, tell the user to re-run `/eureka:verify` to confirm the findings are
  actually closed. Set `agora.json.stage = verify` rather than advancing past it.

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
  Use **per-plan scoping**, not a cumulative `git diff <base_ref>`: see "Per-plan diffs" below.
- `implementation_notes_final.md` records per-repo outcomes.

## Roles — lean orchestrator + dispatched Claude subagents

- **Orchestrator = the in-session Claude** running this skill, kept **lean**. Per plan it: builds the
  context slice + the labeled per-repo diff, **dispatches Claude subagents** for the **implementer (agent A)**
  and **reviewers B + C** (B/C in parallel), collects short **summaries/verdicts + scores**, enforces the
  convergence/guards, and advances `agora.json.stage` after the last plan. It holds **paths + summaries**, not full reviews.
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
seed it: the cross-cutting duties every plan must honor, drawn from the project context and
the tech design — the formatter-baseline rule, doc-sync duties (e.g. regenerate swagger when
routes change), the canonical test commands. **Append** new standing duties as they surface
mid-run (a reviewer finding that reveals one, a ratified decision); never rewrite or trim.
Paste the file's full contents into the `{STANDING_REQUIREMENTS}` slot of **every**
implementer and micro-fix brief. PROJ-57's cycle-3 P1 was a doc-sync duty present in one brief
and silently dropped from the next — memory is not a carry-forward mechanism; this file is.

### Implementer brief template

Compose every implementer brief from this template. Fill every `{SLOT}`; if a slot has no
content, write `none` — never delete a slot line. The plan text, implementer rules prompt,
and project-context block are appended after it, per the loop steps.

```text
You are the implementer for this feature.
Plan: {PLAN_OR_TASK_PATH}
Working set (repos/paths you may touch): {REPO_WORKING_SET}
Prior review to resolve this round: {PRIOR_REVIEW_PATH}
Ratified decisions & intentional deviations (do NOT re-flag or undo): {RATIFIED_AND_DEVIATIONS}
Standing requirements (every item applies to you):
{STANDING_REQUIREMENTS}
Verification commands (run before finishing, report command + result): {VERIFY_COMMANDS}
```

## Pre-check (Plan 0) — before the loop, not part of it

`Plan 0` is a **prerequisites / manual-infra checklist** (the tech-design author writes it with no code
tasks). It is **never dispatched to the implementer** and never counts as a plan round:

1. Read `story-backend-implementation-plan-0.md` and turn each item into a concrete check.
2. Verify what is verifiable from the repos and the environment (config keys present, migration state,
   dependency installed, third-party account/credential reachable). Do **not** create or change anything.
3. Report each item as **met / unmet / cannot verify (needs a human)**.
4. If anything is unmet or unverifiable, **surface it and stop** — ask whether to proceed anyway. These
   are prerequisites: implementing on top of an unmet one produces work that cannot run.
5. No reviewers, no `working_notes.md`, no round counter. Record the outcome in
   `implementation_notes_final.md` under a "Pre-check (Plan 0)" heading.

## Plan sequencing & concurrency (run this before the loop)

"One plan = at most one story" says nothing about **files**. Plans that edit the same file cannot be
worked independently: the earlier implementer gets forced to pull work forward (in a real run, four of
five plans edited one Blade template, and plan 1 had to implement part of plan 2 — which then had no
code left to write). The plans declare their own files, so compute this instead of guessing:

```
plan-graph --plans-dir docs/agora/<feature>/outputs/implementation_plans
```

Act on the output:
- **Concurrency groups** — plans within a group are file-disjoint and MAY be implemented in parallel
  (dispatch their implementer subagents concurrently). Run groups in order.
  **File-disjoint is necessary, not sufficient.** Implementers run tests, and tests that share external
  mutable state will corrupt each other run concurrently — a real run's plans 1+2 were file-disjoint
  but both ran RefreshDatabase suites against the one Sail testing DB, so they had to run sequentially.
  Before parallel dispatch, check what the tests touch (database, ports, containers, fixtures on disk);
  parallelise only when each worker's external state is isolated, and default to sequential when
  unsure — the saving is minutes, the failure is a corrupted run.
- **Overlapping plans** — must run in authored order, never concurrently. Two implementers editing one
  file concurrently will clobber each other; nothing here merges.
- **Pull-forward risk** (a file owned by 3+ plans) — tell each implementer which later plans share the
  file, so pulled-forward work is minimal and recorded rather than accidental.
- A plan whose Files table did not parse is **underspecified**; say so — its overlap is unknown, so
  treat it as overlapping everything and run it alone.

## Per-plan diffs — scope each review to the plan under review

With `no_commit`, every landed plan's changes accumulate in the working tree, so a cumulative
`git diff <base_ref>` while reviewing plan 3 also shows plans 1, 2 and 4. In a real run a reviewer
flagged an already-approved later plan's code as scope creep in an earlier plan's review. Also, the
implementer never runs `git add`, so files it **creates** are untracked and a plain `git diff` cannot
see them at all — whole controllers and test files can go unreviewed.

`plan-diff` (on PATH) handles both:

```
# BEFORE dispatching the implementer for plan N, in each repo:
plan-diff --repo <path> --mark > history/implement/plan-N/marker.json

# building the review prompt for plan N, in each repo:
plan-diff --repo <path> --since history/implement/plan-N/marker.json --label <repo-label>
```

- Take the marker **before** the implementer runs; a marker taken afterwards scopes the plan to nothing.
- Re-use the **same** marker for every review round of that plan — do not re-mark between rounds, or the
  revisions made in response to blockers drop out of the diff.
- Untracked files are included automatically and `.gitignore` is honoured.
- **Always tell the reviewers which plans have already landed** (see the loop's REVIEW step). Scoping the
  diff prevents most false positives; naming the landed plans handles the rest, since the plan under
  review still sits on top of their code.

## The loop (per code plan)

```
for each code plan N (1..N — Plan 0 is handled above, not here):
   1. LOAD    plan-N + requirements_final.md + tech_design_final.md + `git log`/diff of project_dir
              + inputs/implement.md (supplementary notes) + outputs/artifacts/implement/plan-N/working_notes.md
              │
              ▼
   2. IMPLEMENT  the **implementer subagent** the orchestrator dispatches edits real code across the
              working set per plan-N (+ tests) — never the orchestrator itself. Compose its brief from
              the Implementer brief template above, then append plan-N's text, `prompts/implementer.md`,
              and the project-context block. Inside that subagent: a session-account Claude edits
              directly; any other model runs `run-model.sh --preset <agent_a_cmd>` (a write preset).
              See Roles. Do NOT commit.
              Overwrite outputs/artifacts/implement/plan-N/working_notes.md with a 20–30 line state
              snapshot (done / partial / failed approaches / open items / decisions).
              │
              ▼
   3. REVIEW  run BOTH reviewers read-only on the **per-plan** diff (`plan-diff --since <marker>` per
              repo — NOT a cumulative diff; see "Per-plan diffs"). Always append the list of plans that
              have already landed ("Plans 1-2 are landed and approved; their code is in the tree but
              outside this diff"). From round 2 on, also append **that reviewer's own previous review for
              this plan** — both prompts carry prior unresolved blockers at their original severity,
              which is unenforceable without it:
              • run-model.sh --preset <agent_b_cmd> ← prompts/review_b.md (+ B's prior review)  → artifacts/implement/plan-N/review_b.md
              • run-model.sh --preset <agent_c_cmd> ← prompts/review_c.md (+ C's prior review)  → artifacts/implement/plan-N/review_c.md
              │
              ▼
   4. SCORE + TRIAGE  weighted blocker score (P0=100, P1=10, P2=1) across both reviews; Claude VERIFIES
              each finding against the real code first. Resolve P0 → P1 → P2.
              ├─ both approve ─────────────▶ plan N done → next plan
              ├─ valid blocker(s) remain ──▶ 2. IMPLEMENT (revise)
              └─ guards: STOP the plan on P0 unresolved for 2 rounds, or score stagnation for 3 rounds,
                 or round cap — and report.
              each round → history/implement/plan-N/round-NN/ snapshot.

after all selected plans: write outputs/implementation_notes_final.md (per-plan outcome; any no-agreement
plans and their open issues). Set agora.json "stage" = "verify". Do NOT commit.
```

## Outputs

Only the **implementer** subagent writes to `project_dir` (never commits) + overwrites `working_notes.md`.
Reviewer subagents are read-only on the code but **write their own** `review_b.md` / `review_c.md` (a
CLI-wrapping reviewer captures its stdout, cleans + verifies it, and writes the file). Each worker snapshots
to `history/` and returns a summary/verdict; the orchestrator persists nothing else.

## Convergence & guards (per plan)

- **Round** = one IMPLEMENT → REVIEW (B + C) → SCORE/TRIAGE cycle for the current plan.
- **Weighted score** = 100·(#P0) + 10·(#P1) + 1·(#P2), summed across B + C for the plan.
- **`max_rounds`** (resolved via the cascade): hard cap per plan. On reaching it without both
  approving, record the plan as "no agreement — open issues" in `implementation_notes_final.md` and move
  to the next plan (the code stays for you to review).
- **P0 fast-path**: if the same P0 persists for **2 consecutive rounds**, stop that plan and report.
- **Stagnation**: if the weighted score does not improve for **3 consecutive rounds**, stop that plan and report.
- **Converge (plan)** when **both reviewers approve** (zero P0/P1 each — `BLOCKERS:` counts the gating
  P0+P1 only; open `[P2]`s may remain and are recorded per plan in `implementation_notes_final.md` as
  follow-ups). Then the next plan. Score is informational — approval by both is the gate. **Never commit.**

### Next step

Once every selected plan converges, `implementation_notes_final.md` is written, and
`agora.json.stage` is set to `verify`, tell the user the exact next command (with the real feature
name): `/eureka:verify <feature>` — optionally add focus areas to `inputs/verify.md` first.

<!-- shared:amend-path -->
## Amending an approved upstream artifact

A later stage regularly **disproves** something an earlier, already-approved artifact asserted — the
codebase scan shows an AC's premise is false, or upstream shipped something that needs a new story.
This is the normal case, not an exception. Do **not** hand-edit the approved artifact (that destroys
the record of what the reviewers approved) and do **not** proceed on a spec you know is wrong.

Use **`amend`** (on PATH from the plugin's `bin/`). It appends to the artifact's `## Amendments`
section and marks the superseded text in place, leaving the approved body intact:

```
amend --artifact outputs/requirements_final.md --title "<what is wrong>" \
      --class correction|scope-change --raised-by "<this stage/plan>" \
      --supersedes "<verbatim text being replaced>" --change "<what is true instead>" \
      --evidence "<file:line>" --impact "<downstream artifacts now stale>"
```

- **`correction`** — the artifact stated something factually wrong about the codebase. Requires
  `--evidence` (the `file:line` that disproves it). Apply it and tell the user.
- **`scope-change`** — required *behaviour* changes (an AC, a new story, a scope boundary). That is
  the product owner's decision, not yours: `amend` **refuses** it without `--approved-by`. Ask the
  user, then record their sign-off.

Then **propagate**: state explicitly what you did about every artifact listed in `--impact`. A scope
change usually needs the affected stage re-run rather than a plan patched by hand.

## Reviewer-output hygiene

B and C run read-only; strip CLI preamble: **slice** each review from its `## Implementation Review`
heading, read the trailing `VERDICT:` / `BLOCKERS:` lines (+ each blocker's `P0/P1/P2` tag) for the
verdict, score, and count; if the anchors are missing re-run that reviewer once (else save raw + treat as
NEEDS REVISION — never silent-approve). Save cleaned `review_b.md` / `review_c.md` per plan; keep raw in `history/`.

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

## Artifacts

- Code changes in `project_dir` (uncommitted).
- `outputs/implementation_notes_final.md` — per-plan outcomes.
- `outputs/artifacts/implement/plan-N/{working_notes.md,review_b.md,review_c.md}` — working memory.
- `history/implement/plan-N/round-NN/` — permanent per-round snapshots.

## TODO — owner input pending

- **Scoring / guards** — confirm weights, stagnation window, P0 fast-path, round cap.
- **Worktree isolation** — whether to isolate each plan in a git worktree (the diff basis itself is
  now handled by `plan-diff --mark/--since`).
- **Memory** — cross-run memory (deferred suite-wide); `working_notes.md` is the per-plan scratchpad for now.
