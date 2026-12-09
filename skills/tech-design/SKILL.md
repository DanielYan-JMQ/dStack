---
name: tech-design
description: DEPRECATED (v1 SDLC, retired). Do NOT use for new work — use /eureka:sdd-* for one repo, /eureka:prd-* for several repos or a PM PRD. Kept only to finish features already on the v1 suite (the v1 tech-design loop). Invoke explicitly as /eureka:tech-design; no trigger phrases.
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


# tech-design — the tech-design loop (A composes, B + C review)

Claude-native port of agora's `tech-design-sdlc`. **Claude is the author (agent A)**; two configurable
reviewers critique it (agents **B** and **C**), invoked by CLI via `run-model.sh` (on PATH from the
plugin's `bin/`). Produces `tech_design_final.md` + `implementation_plans/plan-*.md`, grounded in the
real codebase.

> **STATUS:** Author + reviewer prompts are written (`prompts/author.md`, `review_b.md`, `review_c.md`),
> including the implementation-plan format. Still to validate live; see **TODO**.

## Preconditions

- Run inside a feature scaffolded by `/eureka:init` whose `outputs/requirements_final.md` exists
  (produced by `/eureka:requirements`).
- **Resolve the config with `resolve-config`** (on PATH from the plugin's `bin/`) — never read
  `agora.json` directly. Values cascade **task → project → skill default**; an empty key inherits:

  ```
  resolve-config --feature-dir docs/agora/<feature> --validate --explain
  ```

  - **`agent_a_cmd`** (author) — MUST resolve to a Claude variant; `--validate` enforces it (exit 4),
    else STOP with an error (see `/eureka:requirements`).
  - **`agent_b_cmd`** (reviewer B) — **Codebase Grounding & Technical Workability**.
  - **`agent_c_cmd`** (reviewer C) — **Requirements Coverage & Completeness**; the resolver supplies a
    reviewer diverse from B. If B and C resolve to the **same** preset, say so and suggest overriding
    one (reviewer diversity is the point of the 3-agent stage). If a reviewer's model call
    fails/unavailable, note it and proceed with the other rather than hard-blocking the stage.
  - `project_dir` (the codebase to reference; empty = repo root), `project_rules_dir`, `max_rounds`.

## Context injected to A (source-of-truth grounding)

- `outputs/requirements_final.md` — the authoritative spec every design decision traces back to.
- The **codebase** at `project_dir` — read existing files before proposing new models/patterns; every
  referenced class/table/service must actually exist.
- `<project_rules_dir>/tech-design-sdlc/codebase_scan.md` (if present) — the "Codebase Scan Guide".
- `inputs/tech-design.md` — human design notes / answers.

## Project context (injected)

Build each worker's context slice with `build-context --rules-dir <project_rules_dir>` (default
`docs/agora/context`; on PATH):
- **author subagent** → `--codebase-scan --discovery-menu` (only the scan guide inlined — full standards
  are deliberately NOT injected during design, to avoid bloat — plus a `discovery/` index it reads on demand)
- **reviewer B (codebase grounding)** → `--codebase-scan --discovery-menu`
- **reviewer C (requirements coverage)** → `--codebase-scan`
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
  the **author (agent A)**, **reviewer B** (codebase grounding), and **reviewer C** (requirements coverage)
  — B and C in parallel; collects short **summaries/verdicts**; **extracts the implementation plans** on
  convergence; decides convergence; owns **user clarification** + advancing `agora.json.stage`. It holds
  **paths + summaries, not full drafts/reviews**.
- **Each worker is a native Claude subagent** in isolated context (construct exactly what it needs). Given
  its role model `agent_X_cmd`:
  - **a Claude on the session account** → does the work **directly**;
  - **codex / antigravity / a different Claude account** → runs `run-model.sh --preset <agent_X_cmd>
    --prompt-file <assembled>`, then **cleans + verifies** (strip preamble; check every cited `file:line`
    against the real codebase — models hallucinate).
  - **writes its own artifact** (`outputs/artifacts/tech-design/{draft.md,review_b.md,review_c.md}`) + the
    round's `history/` snapshot, returns a short summary/verdict.
- **Model per role**: a CLI-wrapping subagent can be a cheap Claude tier; the Claude-native author, Opus.
- Worker subagents are non-interactive — clarification + plan extraction stay with the orchestrator.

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
requirements_final.md ─▶ 1. LOAD    requirements + codebase (project_dir) + codebase_scan + inputs/tech-design.md
                             │
                             ▼
                       2. UNDERSTAND  map the design space against the codebase; list Open Questions
                             │
      ┌── blocking open questions? ──yes──▶ 3. ASK USER (interactive) → persist "## User Response — Round N"
      │                                          in inputs/tech-design.md → back to 2. UNDERSTAND
      │ no
      ▼
  4. DRAFT   compose/update outputs/tech_design_final.md (models, data flow, endpoints, sequence, NFRs,
             risks; reference ONLY things that exist in the codebase). Record a `changes` note describing
             ONLY this round's changes. Working copy → outputs/artifacts/tech-design/draft.md
             │
             ▼
  5. REVIEW  run BOTH reviewers read-only (independently). From round 2 on, append **that reviewer's own
             previous review** so it can tell which of ITS blockers were addressed (both prompts hold
             prior unresolved blockers at their original severity — without this the rule is unenforceable):
             • run-model.sh --preset <agent_b_cmd>  ← prompts/review_b.md (+ draft + repo pointer + B's prior review)  → artifacts/tech-design/review_b.md
             • run-model.sh --preset <agent_c_cmd>  ← prompts/review_c.md (+ draft + requirements + C's prior review)  → artifacts/tech-design/review_c.md
             │
             ▼
  6. TRIAGE  Claude reads ONLY each review's **Blockers + Suggestions** (trimmed to avoid context overload)
             and VERIFIES every cited class/table/file against the real codebase before acting.
             ├─ needs user input ─▶ 3. ASK USER
             ├─ valid blocker(s) ─▶ 4. DRAFT (revise)
             └─ both approve ─────▶ 7. EXTRACT & CONVERGE
             each round → history/tech-design/round-NN/ snapshot; round cap + stagnation guard.
             │
             ▼
  7. EXTRACT & CONVERGE  both reviewers approve → (re)extract per-story implementation plans from the
             design into outputs/implementation_plans/story-backend-implementation-plan-N.md
             (OVERWRITE on every convergence; note: stale higher-N files linger if the plan count shrank —
             flag them). Set agora.json "stage" = "implement". Done.
```

## Outputs

Each worker subagent **writes its own artifact** (`draft.md`, `review_b.md`, `review_c.md`) + the round's
`history/` snapshot, and returns a short summary/verdict. A subagent wrapping a read-only CLI captures its
stdout, cleans + verifies it, and writes the artifact itself. Plan extraction + `agora.json`/stage stay
with the orchestrator; it persists nothing else.

## Convergence & guards

- **Round** = one DRAFT → REVIEW (B + C) → TRIAGE cycle.
- **`max_rounds`** (resolved via the cascade): hard cap. On reaching it without both approving, save
  the current `tech_design_final.md`, note the open blockers, and **stop + report** — do NOT extract plans
  from an unapproved design.
- **Stagnation**: if across **2 consecutive rounds** the combined B+C blockers don't net-decrease, **stop + report**.
- **Converge when BOTH reviewers approve** (`BLOCKERS: 0` each) **and** open questions are resolved. Then
  (re)extract `implementation_plans/story-backend-implementation-plan-N.md` from the design (overwrite;
  stale higher-N files linger — flag them) and set `agora.json.stage = implement`.

### Next step

When both reviewers approve, the implementation plans are (re)extracted, and `agora.json.stage`
is set to `implement`, tell the user the exact next command (with the real feature name):
`/eureka:implement <feature>` — optionally fill `inputs/implement.md` first.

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

B and C run read-only; their raw stdout may carry CLI preamble. For each: **slice** the review from its
`## Tech Design Review` heading, read the trailing `VERDICT:` / `BLOCKERS:` lines for verdict + count, and
if those anchors are missing re-run that reviewer once (else save raw + treat as NEEDS REVISION — never
silent-approve). Save cleaned `review_b.md` / `review_c.md`; keep raw in the round's `history/` snapshot.

**Verdicts.** `APPROVED` / `NEEDS REVISION` / `NEEDS USER INPUT`. On `NEEDS USER INPUT`, do **not** spend a
revision round: collect that reviewer's `### Questions for user`, route to **3. ASK USER**, persist the
answers as `## User Response — Round N` in `inputs/tech-design.md`, then resume at 2. UNDERSTAND. A design
question only the product owner can settle cannot converge through revision, so looping on it just burns
`max_rounds`.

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

- `outputs/tech_design_final.md` — the deliverable.
- `outputs/implementation_plans/story-backend-implementation-plan-N.md` — extracted plans (per story/vertical slice).
- `outputs/artifacts/tech-design/{draft.md,review_b.md,review_c.md}` — working memory.
- `history/tech-design/round-NN/` — permanent per-round snapshots.

## TODO — owner input pending

- **Convergence thresholds** — round cap, stagnation, reviewer-diversity policy when C is unavailable.
- **Memory** — cross-run memory (deferred suite-wide).
