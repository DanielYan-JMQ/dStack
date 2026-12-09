---
name: sdd-design
description: Use to run the SDD design stage for a feature whose spec.md exists — Claude composes design.md grounded in the real codebase (no implementation plans; those come from /eureka:sdd-tasks), with two configurable reviewers (B = codebase grounding + blast radius, C = FR coverage). Invoked as /eureka:sdd-design. Triggers on "sdd design", "design the sdd feature", "run the sdd design stage".
---

# sdd-design — the design loop (A composes, B + C review)

The design stage of the spec-driven (SDD v2) suite. **Claude is the
author (agent A)**; two configurable reviewers critique it (agents **B** and **C**), invoked by CLI via
`run-model.sh` (on PATH from the plugin's `bin/`). Produces `design.md`, grounded in the real codebase —
no implementation plans; those come from a later `/eureka:sdd-tasks` stage.

## Preconditions

- Run inside a feature scaffolded by `/eureka:sdd-init` whose `outputs/spec.md` exists (produced by
  `/eureka:sdd-requirements`).
- **Resolve the config with `resolve-config`** (on PATH from the plugin's `bin/`) — never read
  `agora.json` directly. Values cascade **task → project → skill default**; an empty key inherits:

  ```
  resolve-config --feature-dir docs/agora/<feature> --validate --explain
  ```

  - **`agent_a_cmd`** (author) — MUST resolve to a Claude variant; `--validate` enforces it (exit 4),
    else STOP with an error (see `/eureka:sdd-requirements`).
  - **`agent_b_cmd`** (reviewer B) — **Codebase Grounding & Technical Workability**.
  - **`agent_c_cmd`** (reviewer C) — **FR Coverage & Completeness**; the resolver supplies a
    reviewer diverse from B. If B and C resolve to the **same** preset, say so and suggest overriding
    one (reviewer diversity is the point of the 3-agent stage). If a reviewer's model call
    fails/unavailable, note it and let the round proceed on the other reviewer's feedback — but
    this never shrinks the gate: convergence still requires BOTH reviewers' approval of the final
    draft. A reviewer that stays unavailable means the stage cannot converge — stop + report; the
    remedy is to fix or swap that reviewer's preset (`agent_b_cmd`/`agent_c_cmd`, via the config
    cascade) and re-run the round. User sign-off is an additional gate, never a substitute for a
    missing reviewer.
  - `project_dir` (the codebase to reference; empty = repo root), `project_rules_dir`, `max_rounds`.
- **Suite check:** the resolved config must show "suite": "sdd". If it does not, STOP: this feature
  belongs to the v1 story-based suite — use /eureka:tech-design instead.
- **Stage check:** the resolved `"stage"` must be `"design"`. `outputs/spec.md` merely existing is
  NOT enough — a draft spec sits on disk before the requirements stage converges, and only the
  user's sign-off advances the stage. If stage is still `"requirements"`, finish that stage first;
  if it is already past `"design"`, the design is approved — use the amend path below rather than
  re-running this stage.

## Context injected to A (source-of-truth grounding)

- `outputs/spec.md` — the authoritative spec every design decision traces back to.
- The **codebase** at `project_dir` — read existing files before proposing new models/patterns; every
  referenced class/table/service must actually exist.
- `<project_rules_dir>/tech-design-sdlc/codebase_scan.md` (if present) — the "Codebase Scan Guide" (the
  shared context library serves both suites).
- `inputs/design.md` — human design notes / answers.

## Project context (injected)

Build each worker's context slice with `build-context --rules-dir <project_rules_dir>` (default
`docs/agora/context`; on PATH):
- **author subagent** → `--codebase-scan --discovery-menu` (only the scan guide inlined — full standards
  are deliberately NOT injected during design, to avoid bloat — plus a `discovery/` index it reads on demand)
- **reviewer B (codebase grounding)** → `--codebase-scan --discovery-menu`
- **reviewer C (FR coverage)** → `--codebase-scan`
Pass the output into that worker's prompt. If the dir is absent, `build-context` prints nothing — proceed without it.

Before composing, run `context-audit --rules-dir <project_rules_dir> --repo <project_dir>` (empty
`project_dir` = repo root; on PATH). If the rules dir is absent, `context-audit` exits 2 — skip the
audit and proceed without project context, same as `build-context` above. Otherwise, report its
findings and staleness note to the user, and **do not cite flagged claims** in the design — a flagged
line count or dead file reference becomes a reviewer blocker round. If the audit reports the stamp is
stale (HEAD has moved), say so; the user decides whether to re-verify the context first.

## Roles — lean orchestrator + dispatched Claude subagents

- **Orchestrator = the in-session Claude** running this skill, kept **lean**. It resolves `agora.json`;
  builds each worker's exact **context slice** (via `build-context`); **dispatches Claude subagents** for
  the **author (agent A)**, **reviewer B** (codebase grounding), and **reviewer C** (FR coverage)
  — B and C in parallel; collects short **summaries/verdicts**; decides convergence; owns **user
  clarification** + the `design.md` sign-off + advancing `agora.json.stage`. It holds
  **paths + summaries, not full drafts/reviews**.
- **Each worker is a native Claude subagent** in isolated context (construct exactly what it needs). Given
  its role model `agent_X_cmd`:
  - **a Claude on the session account** → does the work **directly**;
  - **codex / antigravity / a different Claude account** → runs `run-model.sh --preset <agent_X_cmd>
    --prompt-file <assembled>`, then **cleans + verifies** (strip preamble; check every cited `file:line`
    against the real codebase — models hallucinate).
  - **writes its own artifact** (`outputs/artifacts/design/{draft.md,review_b.md,review_c.md}`) + the
    round's `history/` snapshot, returns a short summary/verdict.
- **Model per role**: a CLI-wrapping subagent can be a cheap Claude tier; the Claude-native author, Opus.
- Worker subagents are non-interactive — clarification stays with the orchestrator.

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
spec.md ─▶ 1. LOAD    spec + codebase (project_dir) + codebase_scan + inputs/design.md
              │
              ▼
        2. UNDERSTAND  map the design space against the codebase; list Open Questions
              │
      ┌── blocking open questions? ──yes──▶ 3. ASK USER (interactive) → persist "## User Response — Round N"
      │                                          in inputs/design.md → back to 2. UNDERSTAND
      │ no
      ▼
  4. DRAFT   compose/update outputs/design.md (models, data flow, endpoints, sequence, NFRs,
             risks; reference ONLY things that exist in the codebase). Maintain a `## Changes (Round N)`
             header at the top of the working copy outputs/artifacts/design/draft.md, describing ONLY
             this round's changes ("Initial draft" on round 1). Working copy → outputs/artifacts/design/draft.md
             │
             ▼
  5. REVIEW  run BOTH reviewers read-only (independently). From round 2 on, append **that reviewer's own
             previous review** so it can tell which of ITS blockers were addressed, plus the draft's
             `## Changes (Round N)` header the orchestrator extracts from outputs/artifacts/design/draft.md
             (both prompts hold prior unresolved blockers at their original severity — without this the
             rule is unenforceable):
             • run-model.sh --preset <agent_b_cmd>  ← prompts/review_b.md (+ draft + repo pointer + B's prior review + changes note)  → artifacts/design/review_b.md
             • run-model.sh --preset <agent_c_cmd>  ← prompts/review_c.md (+ draft + spec.md + C's prior review + changes note)  → artifacts/design/review_c.md
             │
             ▼
  6. TRIAGE  Claude reads ONLY each review's **Blockers + Suggestions** (trimmed to avoid context overload)
             and VERIFIES every cited class/table/file against the real codebase before acting.
             ├─ needs user input ─▶ 3. ASK USER
             ├─ valid blocker(s) ─▶ 4. DRAFT (revise)
             └─ both approve ─────▶ 7. CONVERGE
             each round → history/design/round-NN/ snapshot; round cap + stagnation guard.
             │
             ▼
  7. CONVERGE  both reviewers approve → STOP and present design.md to the user for explicit sign-off
             (AskUserQuestion or equivalent). Approval is part of convergence: the stage never sets
             agora.json.stage = "tasks" without it, and no task authoring happens in this stage —
             rejecting the design here costs nothing downstream. On sign-off set agora.json "stage" =
             "tasks". Done.
```

## Outputs

Each worker subagent **writes its own artifact** (`draft.md`, `review_b.md`, `review_c.md`) + the round's
`history/` snapshot, and returns a short summary/verdict. A subagent wrapping a read-only CLI captures its
stdout, cleans + verifies it, and writes the artifact itself. The user sign-off + `agora.json`/stage stay
with the orchestrator; it persists nothing else.

## Convergence & guards

- **Round** = one DRAFT → REVIEW (B + C) → TRIAGE cycle.
- **`max_rounds`** (resolved via the cascade): hard cap. On reaching it without both approving, save
  the current `design.md`, note the open blockers, and **stop + report** — do NOT ask for sign-off on
  an unapproved design.
- **Stagnation**: if across **2 consecutive rounds** the combined B+C blockers don't net-decrease, **stop + report**.
- **Converge when BOTH reviewers approve** (`BLOCKERS: 0` each) **and** open questions are resolved. Then
  STOP and present `design.md` to the user for explicit sign-off (AskUserQuestion or equivalent) —
  approval is part of convergence, and the stage never sets `agora.json.stage = tasks` without it.
  Reviewer approval alone, or the user simply invoking the next stage, is not a sign-off. No task
  authoring happens in this stage; the next stage (`/eureka:sdd-tasks`) derives tasks from the signed-off
  `design.md`. (To change it later, the user adds a `## User Response — Round N` to `inputs/design.md`
  and you run another round.)

### Next step

When both reviewers approve and the user signs off on `design.md` (setting `agora.json.stage` =
`tasks`), tell the user the exact next command (with the real feature name):
`/eureka:sdd-tasks <feature>` — optionally fill `inputs/tasks.md` first.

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

B and C run read-only; their raw stdout may carry CLI preamble. For each: **slice** the review from its
`## Design Review` heading, read the trailing `VERDICT:` / `BLOCKERS:` lines for verdict + count, and
if those anchors are missing re-run that reviewer once (else save raw + treat as NEEDS REVISION — never
silent-approve). Save cleaned `review_b.md` / `review_c.md`; keep raw in the round's `history/` snapshot.

**Verdicts.** `APPROVED` / `NEEDS REVISION` / `NEEDS USER INPUT`. On `NEEDS USER INPUT`, do **not** spend a
revision round: collect that reviewer's `### Questions for user`, route to **3. ASK USER**, persist the
answers as `## User Response — Round N` in `inputs/design.md`, then resume at 2. UNDERSTAND. A design
question only the product owner can settle cannot converge through revision, so looping on it just burns
`max_rounds`.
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

- `outputs/design.md` — the deliverable.
- `outputs/artifacts/design/{draft.md,review_b.md,review_c.md}` — working memory.
- `history/design/round-NN/` — permanent per-round snapshots.

## TODO — owner input pending

- **Memory** — cross-run memory (deferred suite-wide).
