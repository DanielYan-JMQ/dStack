---
name: requirements
description: DEPRECATED (v1 SDLC, retired). Do NOT use for new work — use /eureka:sdd-* for one repo, /eureka:prd-* for several repos or a PM PRD. Kept only to finish features already on the v1 suite (the v1 requirements loop). Invoke explicitly as /eureka:requirements; no trigger phrases.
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


# agora-requirements — the requirements loop (Claude authors, configured model reviews)

Claude-native port of agora's `requirements-sdlc`. **Claude is the author (agent A)**; a configurable
model (**agent B**, resolved via the config cascade) is the independent reviewer, invoked by CLI via
the shared runner. Turns the raw ask in `inputs/requirements.md` into `outputs/requirements_final.md`.

> **STATUS:** Author + reviewer prompts are written (`prompts/author.md`, `prompts/review.md`,
> `story-ac-standard.md`). Still to refine: convergence thresholds and reviewer-output hygiene. See **TODO**.

## Preconditions

- Run inside a feature scaffolded by `/eureka:init` (a `docs/agora/<feature>/` with `agora.json`).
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
    account/version (e.g. `claude-personal`, `claude-opus`) is invoked via `run-model.sh --require-claude`.
  - **`agent_b_cmd`** (reviewer) — any preset.
  - `project_rules_dir`, `git_base_ref`, `max_rounds` — resolved the same way.
- Before drafting anything, confirm the branch itself is fresh — an artifact authored and approved
  against a stale tree is rework waiting to happen.

### Branch freshness gate

Resolve the base ref: `resolve-config --feature-dir docs/agora/<feature>` → `git_base_ref`
(task level may already be set by now; otherwise this falls back to the project/default value).
Then, per repo in the working set:

1. Best-effort `git fetch <remote> <base>` — skip silently if offline. If `git_base_ref` already
   names a remote-tracking ref (`origin/<branch>`, e.g. `origin/UAT`), use it as-is and fetch its
   underlying branch instead (`git fetch origin UAT`) — `git fetch <remote> origin/<branch>` is an
   invalid refspec and would silently leave `origin/<branch>` stale.
2. `git rev-list --left-right --count origin/<base>...HEAD` (if `<base>` is already
   `origin/`-prefixed, use it directly rather than doubling the prefix — `git_base_ref =
   origin/UAT` must not produce `origin/origin/UAT...HEAD`; otherwise fall back to
   `<base>...HEAD` when there is no `origin/<base>`; if neither resolves, say so and stop — do
   not guess a base).
3. Report the ahead/behind counts to the user every run.
4. **If behind ≥ 30 commits: stop and ask** — rebase/merge first (recommended) or proceed on
   the stale tree; record the choice and the counts in this stage's notes. An artifact
   authored and approved against a stale tree is rework waiting to happen (PROJ-57: 289 behind;
   the mid-design rebase invalidated an approved requirements artifact via Amendment A1).

## Project context (injected)

Build each worker's context slice with `build-context --rules-dir <project_rules_dir>` (default
`docs/agora/context`, from `/eureka:setup`; on PATH from the plugin's `bin/`):
- **author subagent** → `--standards --discovery-menu` (concise standards inlined + a `discovery/` index it reads on demand)
- **reviewer subagent** → `--standards` (concise standards inlined; no discovery)
Pass the output into that worker's prompt. If the dir is absent, `build-context` prints nothing — proceed without it.

## Roles — lean orchestrator + dispatched Claude subagents

- **Orchestrator = the in-session Claude** running this skill, kept **lean**. It resolves `agora.json`;
  builds each worker's exact **context slice** (via `build-context`); **dispatches Claude subagents** for
  the **author (agent A)** and the **reviewer (agent B)** (the Agent tool); collects each subagent's short
  **summary/verdict**; decides convergence; and owns **user clarification** + advancing `agora.json.stage`.
  It holds **paths + summaries, not full drafts/reviews** (workers write content to files).
- **Each worker is a native Claude subagent** in isolated context (construct exactly what it needs — never
  your session history). Given its role model `agent_X_cmd`, the subagent:
  - **a Claude on the session account** → does the work **directly** (author / review with its own tools);
  - **codex / antigravity / a different Claude account** → runs
    `run-model.sh --preset <agent_X_cmd> --prompt-file <assembled>`, then **cleans + verifies** the output
    (strip CLI preamble; check every cited `file:line` against the real repo — models hallucinate). This
    replaces a separate orchestrator triage pass.
  - **writes its own artifact** (`outputs/artifacts/requirements/{draft.md,review.md}`) + the round's
    `history/` snapshot, and returns a short summary/verdict.
- **Model per role**: pass each subagent its `agent_X_cmd`. A subagent that only *wraps* a CLI can run on a
  cheap Claude tier; a Claude-native author can be Opus.
- Worker subagents are non-interactive — they **cannot ask the user**; clarification stays with the orchestrator.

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
inputs/requirements.md ─▶ 1. LOAD    read input + agora.json + project context (+ project_rules_dir) + prior draft
                              │
                              ▼
                        2. UNDERSTAND  synthesize (what/users/flows/success/constraints/OOS); list Open Questions
                              │
        ┌── blocking open questions? ──yes──▶ 3. ASK USER  (interactive: AskUserQuestion / discuss)
        │                                          │  persist each exchange as "## User Response — Round N"
        │                                          │  in inputs/requirements.md, then ─▶ back to 2. UNDERSTAND
        │ no
        ▼
   4. DRAFT   write/update outputs/requirements_final.md per prompts/author.md + story-ac-standard.md
              (feature-sliced stories; behavior-only AC, 3–8 each; [TBD] + Open Questions; strict traceability —
               every story traceable to the input or a User Response). Working copy → outputs/artifacts/requirements/draft.md
              (DRAFT is performed by the **author subagent** the orchestrator dispatches — never by the
               orchestrator itself. Inside that subagent: a session-account Claude authors directly with its
               own tools; any other model runs `run-model.sh --preset <agent_a_cmd>`. See Roles above.)
              │
              ▼
   5. REVIEW  assemble the review prompt = prompts/review.md + story-ac-standard.md + the current draft
              + inputs/requirements.md → write to a temp file, then:
              run-model.sh --preset <agent_b_cmd> --prompt-file <temp>   (on PATH from bin/; reviewer READ-ONLY)
              capture stdout → outputs/artifacts/requirements/review.md
              │
              ▼
   6. TRIAGE  Claude VERIFIES each finding against the real input/repo (reviewers hallucinate). Classify:
              ├─ needs user input ─▶ 3. ASK USER
              ├─ valid blocker(s) ─▶ 4. DRAFT (revise)
              └─ no blockers ──────▶ 7. CONVERGE
              each round → history/requirements/round-NN/ snapshot (draft + review + triage);
              round cap + stagnation guard (agora-style) — stop & report if not converging.
              │
              ▼
   7. CONVERGE  reviewer clean AND user approves → set agora.json "stage" = "tech-design". Done.
```

## Prompts & standard (bundled — self-contained)

Found via this skill's base directory (provided when the skill is invoked), so nothing depends on the agora repo:
- `story-ac-standard.md` — the **Story & AC Standard** (feature-sliced stories; behavior-only, testable,
  specific AC, 3–8 per story; traceability; no invented behavior). The authoritative bar.
- `prompts/author.md` — the author (agent A) rules, layered on the standard.
- `prompts/review.md` — the reviewer (agent B) rubric + the stdout output format (ends with parseable
  `VERDICT:` / `BLOCKERS:` lines).

## Outputs

Each worker subagent **writes its own artifact** (`draft.md`, `review.md`) and the round's `history/`
snapshot, then returns a short summary/verdict. A subagent that wraps a read-only CLI (`codex --sandbox
read-only`, `agy --mode plan`) captures the CLI's stdout, cleans + verifies it, and writes the artifact
itself. The orchestrator persists nothing beyond `agora.json`/stage — it works from the summaries + paths.

## Convergence & guards

- **Round** = one DRAFT → REVIEW → TRIAGE cycle.
- **`max_rounds`** (resolved via the cascade): hard cap. On reaching it without agreement, save the
  current `requirements_final.md`, append a short "no full agreement after N rounds — open issues: …"
  note, and **stop + report**.
- **Stagnation**: if across **2 consecutive rounds** the reviewer's blockers do not net-decrease (nothing
  resolved, or resolved ones replaced at equal/higher count), **stop + report** — don't spin.
- **Converge when** the reviewer returns `VERDICT: APPROVED` (`BLOCKERS: 0`) **and** there are no open
  Questions-for-User. Then present `requirements_final.md` to the user for a quick sign-off and set
  `agora.json.stage = tech-design`. (To change it later, the user adds a `## User Response — Round N` to
  `inputs/requirements.md` and you run another round.)

### Next step

When the stage converges (reviewer clean AND user approves) and `agora.json.stage` is set to
`tech-design`, tell the user the exact next command (with the real feature name):
`/eureka:tech-design <feature>` — optionally fill `inputs/tech-design.md` with constraints first.

## Reviewer-output hygiene

A reviewer's raw stdout may include CLI preamble / log lines around the actual review. Before saving:
- **Slice** the review from its `## Requirements Review` heading to the end; drop anything before it.
- Read the machine-readable tail — the last `VERDICT:` and `BLOCKERS:` lines — for the decision + count.
- If those anchors are **missing** (reviewer ignored the format), do NOT silently treat it as approved:
  re-run the reviewer once reminding it to follow the format; if still malformed, save the raw output,
  treat the round as **NEEDS REVISION**, and surface it.
- Save the cleaned review to `outputs/artifacts/requirements/review.md`; keep the raw in the round's `history/` snapshot.

<!-- shared:backgrounding -->
### Long model calls must not run in a capped foreground

A big review can take many minutes, and a
harness that caps foreground commands (Claude Code caps Bash at 10 minutes) will kill it mid-flight,
leaving a truncated or 0-byte artifact. Dispatch long calls in the background and poll, and give
`run-model.sh --timeout` a value below the point you would give up. `run-model.sh` enforces that
timeout itself (killing the whole process tree) and exits **124** on a kill and **6** on empty output —
neither is a verdict. Never record a killed or empty call as an approval; re-run it.

## Artifacts (from the agora-init layout)

- `outputs/requirements_final.md` — the deliverable.
- `outputs/artifacts/requirements/{draft.md,review.md}` — working memory (overwritten each round).
- `history/requirements/round-NN/` — permanent per-round snapshots.

## TODO — owner input pending

- **Memory** — cross-run memory (deferred suite-wide).
