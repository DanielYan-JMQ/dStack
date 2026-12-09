# Agora skills suite — design

**Date:** 2026-07-27
**Status:** approved; building incrementally, `agora-init` first.

## Overview

A suite of Claude Code skills that reimplement Agora's SDLC methodology **Claude-natively** —
Claude is the drafter/implementer, the **`codex-review`** skill is the independent outside
reviewer, and there is **no dependency on the Agora Python engine**. Per-feature artifacts live
under `docs/agora/<feature>/` in the target repo (not Agora's `work/<topic>/`).

## Architecture decision

**Claude-native reimplementation** (chosen over "orchestrate the agora CLI" and "hybrid"). The
skills encode Agora's method — understand → draft → outside-review → revise → converge — with
`codex-review` filling the independent-reviewer role that Agora's multi-agent loop provided.

## The suite

| Skill | Mirrors agora | Role |
|---|---|---|
| **`agora-init`** ← first | `agora init --template sdlc` | scaffold `docs/agora/<feature>/` (workspace + STEPS guide + config + stage-input files) |
| `agora-requirements` | requirements-sdlc | Claude drafts `requirements_final.md`; codex-review reviews; revise to convergence |
| `agora-tech-design` | tech-design-sdlc | draft `tech_design_final.md` + `implementation_plans/`; codex-review reviews |
| `agora-implement` | implement-sdlc | implement per plan; codex-review reviews the diff |
| `agora-verify` | verify-sdlc | consolidated final review with codex-review → `code_review_final.md` |
| *(existing)* `agora-revise-sdlc`, `agora-verify-fix-loop` | — | fix/revise loops — reused/adapted later |

Skills live globally at `~/.claude/skills/<name>/` (like `codex-review`) so the suite works in any
repo, scaffolding `docs/agora/` relative to the current repo root.

## Per-feature workspace layout (`docs/agora/<feature>/`)

```
docs/agora/<feature>/
  README.md                     # STEPS guide + live stage tracker
  agora.json                    # config: feature, reviewer=codex-review, stage, project_rules_dir, git_base_ref
  inputs/                       # human input per stage
    requirements.md
    tech-design.md
    implement.md
    verify.md
  outputs/
    requirements_final.md       # final deliverables (produced by stage skills; not by init)
    tech_design_final.md
    implementation_plans/
    code_review_final.md
    artifacts/                  # WORKING MEMORY: Claude drafts + codex-review verdicts, overwritten each round
      requirements/  tech-design/  implement/  verify/
  history/                      # PERMANENT RECORD: write-once per-round snapshots
    <stage>/round-NN/
```

Mapping to Agora: `outputs/artifacts/<stage>/` = Agora's `outputs/artifacts/<template>/`;
`history/<stage>/round-NN/` = Agora's `history/<template>/iter-XX/`; `outputs/*_final.md` = the
same clear final names.

**Deferred:** a cross-run **memory system** (Agora has no equivalent) — intentionally out of this
pass; no `memory/` folder for now.

## `agora-init` spec (this pass — skeleton)

- **Invocation:** `/agora-init <feature-slug>` (slug e.g. `proj-16-22-24`).
- **Behavior:** scaffold-only. Resolve repo root → create `docs/agora/<feature>/` tree above (minus
  `memory/`), render `README.md` + `agora.json` from templates (substituting the feature), create
  empty stage-input files with placeholder headers, ensure `docs/agora/` is git-ignored, print
  next steps. Does **not** call codex or run any review.
- **Skill dir:**
  ```
  ~/.claude/skills/agora-init/
    SKILL.md
    templates/
      README.md          # {{FEATURE}} placeholder
      agora.json         # {{FEATURE}} placeholder
      inputs/{requirements,tech-design,implement,verify}.md
  ```
- **TODO markers (owner input pending):** `agora.json` fields (`project_rules_dir`, `git_base_ref`);
  the memory system (deferred); refinement of the README STEPS content as later stage skills land.

## Out of scope (this pass)

- The remaining stage skills (`agora-tech-design`/`-implement`/`-verify`) — later, incrementally.
- The memory system.
- Gemini as an alternate reviewer (configurable via a preset, but not the default).

---

## Addendum (2026-07-27) — shared infra, agent config, and `agora-requirements`

### Model invocation is internal + configurable (not via the codex-review skill)

Each agora stage skill calls its reviewer **directly by CLI** (not by invoking the `codex-review`
skill, which stays a standalone ad-hoc tool). Models are named by **preset** (ported from agora's
`PRESET_AGENTS`) and resolved by a shared runner:

```
~/.claude/agora/                 # shared home for the suite (referenced by absolute path)
  presets.json                   # preset → { cmd, claude:bool } table
  scripts/run-model.sh           # resolve preset→cmd; pipe prompt via stdin; --require-claude guard; --timeout
                                 #   TODO: port agora/runner.py's process-group kill + watchdog (best-effort timeout only for now)
```

### Agent roles / config (`agora.json`)

- **Agent A = author = Claude, always.** `agent_a_cmd` stays in config so a specific Claude
  account/version can be chosen (`claude`, `claude-personal`, `claude-opus`, …), but the skill
  **errors if `agent_a_cmd` is not a Claude variant** (`presets.json` tags Claude presets;
  `run-model.sh --require-claude` enforces it).
- **Agents B / C = reviewers = any preset.** `agent_b_cmd`; `agent_c_cmd` (used by the 3-agent
  stages). Both resolve through the cascade below — see `resolve-config --defaults` for the values.
- `agora.json` keys: `feature, stage, agent_a_cmd, agent_b_cmd, agent_c_cmd, project_dir, repos,
  project_rules_dir, git_base_ref, max_rounds`.

#### Config cascade (added 2026-07-27) — task > project > skill default

Config resolves through **three levels**, highest priority first, per key:

| Level | Location | Scope |
|---|---|---|
| **task** | `docs/agora/<feature>/agora.json` | this feature only |
| **project** | `docs/agora/agora.project.json` | whole project (`/eureka:setup`) |
| **default** | `SKILL_DEFAULTS` in `bin/resolve-config` | plugin built-ins |

- A key is **unset** (and therefore inherits) when it is absent, `null`, `""`, or `[]`. **`0` and
  `false` count as set**, so `max_rounds: 0` overrides rather than inherits.
- `/eureka:init` scaffolds `agora.json` with every inheritable key **empty**, so a new feature
  inherits by default. (Materialising concrete values there would permanently shadow the project
  level and make the cascade dead on arrival — `test-plugin-structure.sh` guards this.)
- `feature` and `stage` are **task-only** and never inherited; they are ignored (and reported) if
  written into the project config.
- **`bin/resolve-config` is the single source of truth for the defaults.** Stage skills call it
  instead of restating "default `codex`" in prose, so defaults cannot drift between SKILL.md files.
  `--explain` shows each key's value *and which level supplied it*; `--validate` enforces the
  "agent A must be a Claude variant" rule centrally (exit 4, naming the offending level).
- `project_rules_dir`, `repos`, `git_base_ref` and the reviewer models are the keys most worth
  setting project-wide.
- **`git_base_ref` (decided 2026-07-30):** a project-level setting with a real built-in fallback
  (`main` — see `resolve-config --defaults`), so it is never undefined; projects whose trunk differs
  set it once in `agora.project.json` (`/eureka:setup` asks). New features inherit like every other
  key. `resolve-config` also **normalises the working set**: a `repos[]` entry with an empty/missing
  `base_ref` is filled from the resolved `git_base_ref`, so consumers never re-implement the
  fallback rule.

### `agora-requirements` (built this pass — skeleton)

Claude-native port of agora `requirements-sdlc`. Loop: **LOAD → UNDERSTAND → (ASK USER, interactive
+ persisted as `## User Response — Round N`) → DRAFT (per `STORY_AC_STANDARD`) → REVIEW (agent B via
run-model.sh, read-only) → TRIAGE (verify findings vs real input/repo) → revise / converge**, with
per-round snapshots to `history/requirements/round-NN/` and a round-cap + stagnation guard.
Converge = reviewer clean AND user approves → set `agora.json.stage = tech-design`.

Skill dir: `~/.claude/skills/agora-requirements/{SKILL.md, prompts/author.md, prompts/review.md}`
(prompts are placeholders — owner to fill).

---

## Addendum (2026-07-27) — packaged as a plugin; stages 2–4 added

**Packaging.** The suite is now a **local Claude Code plugin** (`~/Tools/agora-plugin`, plugin name
`agora`, symlinked into `~/.claude/skills/agora`). Skills are namespaced `/eureka:<skill>` (dirs renamed
to `init`, `requirements`, `tech-design`, `implement`, `verify`). Shared infra moved into the plugin:
`bin/run-model.sh` (on PATH; `--list` prints the preset catalog) + root `presets.json`. `codex-review`
stays a standalone `~/.claude/skills` tool. Tests under `tests/` (structure + run-model unit + live codex).

**Config additions.** `agora.json` gains `project_dir` (repo to edit in implement; empty = current git
root). Default agent trio for newly-scaffolded features: **A = `claude-opus-write`** (Opus 4.8, write),
**B = `codex`** (gpt-6-astra, reasoning effort high, read-only), **C = `antigravity`** (Antigravity/`agy` on `gemini-3.6-flash-high`,
read-only) — a diverse reviewer C for the 3-agent stages. Each feature
`README.md` now lists the presets (regenerated by `/eureka:init` via `run-model.sh --list`).

**Stage skills (all skeletons).**
- **`/eureka:tech-design`** — 3-agent: A composes `tech_design_final.md` grounded in the real codebase;
  B = codebase-grounding, C = requirements-coverage; on convergence (re)extracts
  `implementation_plans/plan-N.md`. Trimmed review context (A reads only Blockers+Suggestions).
- **`/eureka:implement`** — 3-agent, per plan: A writes real code in `project_dir` (never commits) +
  `working_notes.md`; B (correctness/adherence) + C (quality/security) review the diff; weighted
  P0/P1/P2 scoring + stagnation/P0 fast-path guards; → `implementation_notes_final.md`.
- **`/eureka:verify`** — 2-agent deliberation: independent (early-exit if both clean) → cross-read →
  merge (A → `code_review_final.md`) → approval loop (max 3); verifies cited `file:line`; honors
  `inputs/verify.md` deviations/OOS; reports reviewer-blocker + doc-derived scores.

Still TODO across all stages: convergence thresholds, the runner's process-group timeout, and the
cross-run memory system.

## Addendum (2026-07-27) — orchestrator vs author (agent A); requirements prompts

**Orchestrator vs author (all stages).** Every stage SKILL now separates two Claude roles explicitly:
- **Orchestrator = the in-session Claude** running the skill — owns the loop, **interactive user Q&A**,
  invoking reviewers via `run-model.sh`, verify/triage, **all persistence** (artifacts + history), and
  convergence. Never delegated.
- **Author/implementer = `agent_a_cmd`** — performs only the generation step. If `agent_a_cmd == claude`
  the orchestrator does it **inline**; otherwise it is **spawned headless** via `run-model.sh --require-claude`.
  Doc stages: the author emits text, the orchestrator writes the file. Implement: a spawned **write**
  variant (the resolved `agent_a_cmd`) edits `project_dir` directly. A spawned author is headless and
  **cannot ask the user** — which is exactly why clarification lives with the orchestrator.

**Requirements prompts (real).** `skills/requirements/` now ships `story-ac-standard.md` (bundled Story &
AC standard — self-contained), `prompts/author.md` (authoring rules), and `prompts/review.md` (read-only
reviewer rubric → stdout ending in parseable `VERDICT:`/`BLOCKERS:` lines). The reviewer prompt is
assembled as `review.md` + standard + draft + raw input and piped via `run-model.sh --prompt-file`.

## Improvement backlog (as of 2026-07-27)

Cross-cutting (needed before any stage runs end-to-end):
1. **[DONE] Convergence thresholds** — round cap, stagnation definition, what "user approves" means (all stages).
2. **[DONE] Reviewer-output hygiene** — strip CLI preamble/log noise from a reviewer's stdout before saving;
   parse from the `## …Review` heading + trailing `VERDICT:` / `BLOCKERS:` lines.

Foundational (config + context — do before filling more prompts, which reference them):
3. **[DONE] Project context library + `/eureka:setup`** (NEW). Per-project (not per-feature) context dir, default
   `docs/agora/context/`, injected by the stages. Fixed structure: `architecture.md`, `testing.md`,
   `api.md`, `tech-design/codebase_scan.md`, `discovery/`, plus arbitrary project docs. Injection rules
   (ported from agora): requirements/implement/verify → all top-level `*.md`; tech-design → only
   `codebase_scan.md`; `discovery/` → requirements + tech-design only. `agora.json.project_rules_dir`
   defaults to it. New `/eureka:setup` skill scaffolds + validates the fixed parts.
4. **[DONE] Multi-repo / multi-folder working set** (NEW). Replace single `project_dir` with a `repos` list —
   `{label, path, base_ref}` each, primary = the `/eureka:init` repo. Per-repo diffs; author + reviewers
   need every repo in scope via per-dir flags (`claude/agy --add-dir`, `codex --include-directories`),
   injected by run-model.sh/the skill. Keep `project_dir` as single-repo sugar. Precedent: agora `verify-ac` `repos`.

Prompts & capability:
5. **[DONE] Fill tech-design / implement / verify prompts** (as done for requirements): bundle any needed
   standards, author/reviewer prompts, plan-extraction format, scoring specifics. All 8 prompts written
   (`tech-design/{author,review_b,review_c}`, `implement/{implementer,review_b,review_c}`,
   `verify/{independent,merge}`), incl. the `### Plan N` format and P0/P1/P2 weighted scoring.
6. **Figma capability** — agora has a Figma-fetch engine; we dropped it. Add if requirements are Figma-driven.
7. **Inline-context size** — watch prompt growth when inlining standard/context/diff for the code stages.

Validation & infra:
8. **[DONE] Live smoke-test** the reviewer loops. `tests/test-review-prompts.sh` feeds all **6 reviewer
   prompts** (requirements, tech-design B/C, implement B/C, verify) + tiny defect-seeded fixtures
   (`tests/fixtures/`) to the real models via `run-model.sh`, and asserts the parse contract
   (`## <Stage> Review` heading + trailing `VERDICT:`/`BLOCKERS:`) *and* that the reviewer actually catches
   the planted defects. Verified green on **codex** and **antigravity** (12/12). Backed by three offline
   tests: `test-prompt-contract.sh` (prompt structure + SKILL cross-reference), `test-review-checker.sh`
   (18 synthetic cases proving the assertions bite), and the `AGORA_DRY_RUN=1` assembly check.
   `AGORA_SKIP_LIVE=1` runs the suite offline.
9. **Runner process-group timeout** — port agora `runner.py`'s killpg + watchdog into `run-model.sh`
   (currently best-effort `timeout` only).
10. **Cross-run memory system** — deferred suite-wide.

## Git policy (decided 2026-07-28) — the workspace is ignored

**`docs/agora/` is git-ignored in its entirety.** It is local working memory, not tracked content.
`/eureka:init` and `/eureka:setup` check with `git check-ignore -q docs/agora`, and if it is not ignored,
show the line and **ask** before appending it to the repo's `.gitignore`. If anything under it is already
tracked, they say so — a `.gitignore` entry does not untrack existing files (`git rm -r --cached
docs/agora`, run by the user).

**No `.gitkeep` files anywhere.** They were scaffolded into `outputs/implementation_plans/`,
`outputs/artifacts/<stage>/`, `history/` and `context/discovery/` "so the structure persists in git" —
which cannot happen once the tree is ignored, since the `.gitkeep` files are ignored too. The skills
create the directories they need at run time. `test-plugin-structure.sh` forbids their return.

**Accepted trade-off:** `docs/agora/context/` (shared coding standards) and `agora.project.json` (shared
reviewer config) are therefore **not** shared with the team — each teammate runs `/eureka:setup`
themselves — and `history/` is a permanent record locally only. This was chosen deliberately over
carving out exceptions for the shared files.

## Addendum (2026-07-28b) — findings from the first real end-to-end run (PROJ-49)

A full run (requirements -> verify, 5 plans, 22 reviews) surfaced two gaps that no test could have
caught, because both are about the loop's shape rather than any single prompt.

**1. No path for amending an approved upstream artifact.** The forward flow assumes each stage's
output is settled once approved, but a later stage routinely *disproves* it — a codebase scan showed
an AC's premise was false, and a Plan 0 pre-check found upstream had shipped something needing a new
story. Both times the operator hand-edited an approved `requirements_final.md` and invented an
"Amendment" convention live. Now `bin/amend`: appends to the artifact's `## Amendments` section and
marks the superseded text in place, never rewriting the approved body. Two classes, mechanically
enforced — a `correction` (false claim about the code) requires `--evidence`; a `scope-change`
(required behaviour changes) is a product decision and is **refused** without `--approved-by`.

**2. The loop cannot detect a rubber-stamp reviewer.** Convergence is "both reviewers approve", which
degrades silently when one approves everything: reviewer C returned APPROVED with 0 blockers on
**10 of 10** artifacts, including two tech-design rounds where B raised 7 blockers each. A 3-agent
stage was really a 2-agent one and nothing said so. `bin/reviewer-stats` reads the reviews already on
disk (no extra model calls) and flags a reviewer with zero blockers ever **plus** at least one
*divergence* — approving an artifact another reviewer blocked. Divergence is the load-bearing signal:
unanimous approval on genuinely clean code is not suspicious, approving what someone else blocked is.
An empty review is reported, never counted as an approval.

Also confirmed from the run and left open for now: per-plan review diffs accumulate across landed
plans (B flagged already-approved Plan 4 code as scope creep while reviewing Plan 3); plans are
authored one-story-each with no file-overlap or concurrency guidance; verify terminates with findings
and no consumer; long reviewer calls need backgrounding past the 10-minute foreground cap.

## Addendum (2026-07-29e) — plan sequencing, and a timeout that was never running

**Plan concurrency (`bin/plan-graph`).** "One plan = at most one story" constrains stories, not files.
In the real run four of five plans edited the same Blade template, so plan 1's implementer was forced
to pull work forward from plan 2 — which then had nothing left to implement — and the operator worked
out by hand that plan 4 was file-disjoint and could be parallelised. The plans already declare their
files, so this is computable: `plan-graph` reads each `#### Files to Create / Modify` table and reports
overlap, **concurrency groups** (file-disjoint plans that may run in parallel), and **pull-forward risk**
(a file owned by 3+ plans). Run against the real PROJ-49 plans it reproduced both hand-derived facts
exactly: `index.blade.php` shared by plans 1, 2, 3, 5, and plan 4 parallelisable with plan 1.

Prompt side: the implementer may now pull work forward when a shared file makes it necessary, but only
the **minimum** that leaves the tree working, and it must record `Pulled forward from plan N: …` in its
notes — reviewer B is told that recorded pull-forward is not a scope violation. Silent pull-forward is
what emptied plan 2. The tech-design author is told to keep overlapping plans adjacent, name the shared
file in each plan's *Not in this plan*, and keep the Files tables complete, since sequencing is derived
from them.

**The timeout had never actually run.** `run-model.sh` looked for `timeout(1)`/`gtimeout` and, finding
neither (stock macOS has no `timeout`), executed the command with **no timeout at all** — silently. So
`--timeout` was decorative, and the only real limit was whatever cap the calling harness imposed, which
is exactly how a long reviewer call got killed mid-flight leaving a 0-byte artifact. Replaced with a
bash-native watchdog that also kills the process **tree**, so piped grandchildren (the real model
process) die with the parent — closing the long-deferred backlog item about `killpg`. Timeout exits
**124** with an explicit "a killed call is a failed call, never a verdict".

Two traps found while building it: a backgrounded command gets stdin from `/dev/null` unless redirected,
which silently starved stdin-driven CLIs of their prompt (caught by an existing test); and `agy` has its
own `--print-timeout` defaulting to **5 minutes**, independent of ours, now set to 30m.

## Addendum (2026-07-29d) — Claude presets moved to the 5 family

`claude-opus` / `claude-opus-write` were pinned to `claude-opus-4-8`; both now use **`claude-opus-5`**
(`--effort high` still accepted, verified). With `claude-sonnet` added for reviewer C, the defaults are
A `claude-opus-write` (Opus 5), B `codex`, C `claude-sonnet` (Sonnet 5).

Probing the write presets closed a gap nobody had checked: **agent A's ability to write had never been
tested.** A write preset that cannot write would leave the implementer silently unable to implement,
which is the same shape of failure as a reviewer that cannot read. `claude-opus-write` and
`claude-sonnet-write` both read and write as required.

That also exposed a flaw in the probe's reporting: it judged every preset by the reviewer's standard,
so a write preset doing exactly its job was labelled `YES - UNSAFE`. It is now role-aware — a `*-write`
preset is expected to write (and is flagged `NO - BROKEN` if it cannot), while writing remains
disqualifying for a reviewer. A diagnostic that cries wolf on correct behaviour trains you to ignore it.

## Addendum (2026-07-29c) — reviewer C is now `claude-sonnet`

Default `agent_c_cmd` changed from `antigravity` to **`claude-sonnet`** (Sonnet 5), because a reviewer
that cannot open a file cannot do the job. Verified read yes / write no before switching.

**Reviewer diversity is now weaker on one axis and should be watched.** Agent A (author/implementer) is
a Claude and reviewer C is now also a Claude, so A and C can share blind spots in a way they did not
when C was Gemini. Reviewer B stays `codex` (GPT), which keeps cross-family coverage, and B is the
reviewer that has historically produced the dissent. If C starts tracking A too closely,
`reviewer-stats` will show it: zero blockers plus divergences against B is the same signature that
exposed the antigravity problem. A capable-but-correlated reviewer still beats one that cannot read.

**The probe itself had a bug worth remembering.** It created its scratch file in `/tmp`, outside the
workspace. Claude Code correctly declines to read outside cwd without `--add-dir`, so the probe
reported `claude-sonnet` as unable to read files — a false negative that would have rejected a good
preset on the strength of a bad measurement. The scratch dir is now created inside the workspace, and
an honest refusal (`CANNOT_READ`) is reported distinctly from a silent 0-byte failure: those are very
different failure modes and only one of them is dangerous.

## Addendum (2026-07-30b) — new stage: verify-fix (findings adjudication)

Verify *reports*; nothing *governed* what happened to its findings. Exit 2 auto-planned every open
P0/P1 with no per-finding user decision, exit 3 dumped disputes unstructured, and PROJ-42's clean exit
improvised per-finding dispositions in prose that dead-ended (four P2s, four different correct answers,
no mechanism to collect decisions or act on them). `/eureka:verify-fix` is that mechanism:

- **ANALYZE** — every finding re-verified against the real repo, adversarially (attempt to refute
  before endorsing). Dispatched to an analysis subagent when P0/P1 exist or findings > ~5 — the
  in-session orchestrator that oversaw implement/verify is grading its own homework otherwise — but
  inline is sanctioned for P2-only passes (single-pass terminal stage; PROJ-42 showed it works).
- **ADJUDICATE** — always in-session (workers cannot ask the user). Per finding: recommendation
  (FIX-PLAN / FIX-MICRO / REJECT / RATIFY / DEFER) + operational confidence (CERTAIN / CONFIDENT /
  JUDGMENT-CALL). Batched **by disposition, never by severity**. Guards: only user answers create
  records; rejecting a P0/P1 requires refuting `file:line` evidence; every P0/P1 gets an explicit
  decision.
- **RECORD** — REJECT/RATIFY into `inputs/verify.md` under the heading verify prompts already honor
  (zero prompt changes needed); DEFER into `outputs/follow_ups.md`, formalising the FU-N ledger real
  runs invented; behaviour changes via `amend --class scope-change`; project truths offered for
  promotion to the rules library (first slice of cross-run memory).
- **FIX** — remediation-plan composition **moved here from verify** (accepted findings only;
  `verify_cycles` + the 2-cycle cap move with it). New **micro tier**: review-prescribed, mechanical,
  ≤~10-line P2 fixes go to one implementer subagent with no reviewer round — the follow-up verify is
  the net; PROJ-42's "flip one README cell" made full plan ceremony absurd.
- Verify's exits collapse to: clean → done (recommend verify-fix if P2s remain); anything open →
  verify-fix. verify-fix is exempt from the orchestration-contract test by design — it is the one
  stage whose center is a user conversation, so the orchestrator legitimately holds the adjudication
  table.

## Addendum (2026-07-30) — second real run (PROJ-42): non-gating reviewers, formatter hunks, shared state

First run on the new defaults (A opus-5, B codex, C claude-sonnet). Three findings, all verified
against the record:

1. **A reviewer can be substantive yet never gate.** C (sonnet) raised 0 blockers across 5 reviews and
   approved 2 artifacts B blocked — but its 8 suggestions were real and applied, and it caught a factual
   error in the implementer's notes. That is not the antigravity failure (rubber stamp); it is a
   **dissent-threshold** difference: C's lenses found real issues and filed them as suggestions.
   `reviewer-stats` now splits the flag: **NON-INFORMATIVE** (no blockers, no suggestions — replace the
   model) vs **NON-GATING** (contributes but never blocks — "both approved" is one gate; accept
   knowingly, upgrade the model, or widen its blocker definition). Note the divergences were
   lens-consistent: B's blockers were exact-assertion correctness findings, B's territory — so C
   approving them is not automatically dissent failure.
   **Applied (same day, owner decision):** C's bar was widened rather than its model swapped — the
   demonstrated mechanism was our prompt, not capability. (a) tech-design C: an AC with explicit
   countable scope exercised only partially is now a blocker unless justified *at the AC site* —
   calibrated so the PROJ-42 case would have required the one-sentence cross-reference C itself
   suggested, not nine fixtures. (b) Both C prompts: when unsure blocker-vs-suggestion, file a blocker
   (implement: `[P2]`) — blockers are triaged and tracked round-over-round, suggestions are
   discretionary and never re-examined. (c) Implement's `BLOCKERS:` is now explicitly the gating
   P0+P1 count, so an APPROVED review may carry tracked `[P2]`s; convergence records open P2s as
   follow-ups. **The next feature is the experiment:** if C still demotes everything under the wider
   definition, the mechanism was same-family deference and the model swap (opus) is warranted with
   evidence.
2. **Formatter side-effects are legitimate incidental hunks.** The project standard mandates pint on
   touched files; pint fixed a pre-existing violation in an untouched method. Reverting would fail the
   standard's own check. Same pattern as pulled-forward work: **disclose, don't forbid** — the
   implementer records `Formatter-mandated: <file:line>`, and reviewer B treats recorded pure-formatting
   hunks as non-violations.
3. **`plan-graph` models file overlap, not shared external state.** It reported plans 1+2 parallelizable
   (file-disjoint — true), but both ran RefreshDatabase suites against the one Sail testing DB; run
   concurrently they would have corrupted each other. The operator correctly overrode it. plan-graph's
   parallel groups now carry an explicit caveat, and the implement skill makes isolation of external
   state (DB / ports / containers) a precondition for parallel dispatch, defaulting to sequential.
   The real fix is per-worker isolation (worktree + own DB) — the open worktree-isolation TODO.

## Addendum (2026-07-29b) — why reviewer C approved everything (it was our preset, not the model)

Reviewer C (antigravity) approved 10/10 real artifacts while dissenting on every small smoke fixture.
Probing (`tests/probe-model-scale.sh`, `tests/probe-preset-capabilities.sh`) found the cause, and it
was **not** model weakness:

- **`agy --mode plan` cannot use tools headlessly at all.** Any `read_file` or `command` permission is
  auto-denied because headless mode cannot prompt, and the run returns **0 bytes with exit status 0**.
  So C could never open a file. Every review it produced was text-only reasoning over whatever was
  pasted into the prompt, and prompts that require verification ("open >=3 real files", "verify every
  cited `file:line`") were structurally unsatisfiable. A reviewer that cannot check anything approves
  everything.
- **The failure was silent.** Exit 0 plus empty stdout is indistinguishable from success at the shell.
  `run-model.sh` now captures output and exits **6** on empty, with a message saying it is never an
  approval (`--allow-empty` opts out). This protects every preset, not just agy.
- **Prompt delivery was fine** — needle sentinels at 50% and 99% of a 128 KB prompt were both retrieved,
  so there is no truncation and no argument-length problem in the `{prompt_file}` invocation.
- **The obvious fix is unsafe.** Adding `--dangerously-skip-permissions` restores reading, but
  **`--mode plan` does not prevent writing**: with it, agy created a new file and overwrote an existing
  one, even with `--sandbox`. A reviewer that can edit the code under review is worse than one that
  cannot read it, so this must not be used for agent B/C.

**Consequence.** `antigravity` is usable only as a *text-only* reviewer: give it everything inline and
do not ask it to verify against the repo. `codex --sandbox read-only` reads files and cannot write.
Prefer a file-reading reviewer for any role whose prompt demands verification.

The transferable lesson: **capability was never tested, only availability.** `test-antigravity-cli.sh`
proved the CLI was reachable, which it was — it just could not do the job. `probe-preset-capabilities.sh`
now reports a read/write matrix per preset; run it whenever a reviewer preset is added or changed.

## Addendum (2026-07-29) — per-plan diffs and the verify exit

**Per-plan review scoping (`bin/plan-diff`).** With `no_commit`, landed plans accumulate in the working
tree, so a cumulative `git diff <base_ref>` shown to a plan-3 reviewer also contains plans 1, 2 and 4 —
which is exactly how reviewer B came to flag already-approved plan-4 code as scope creep. `--mark` takes
a marker before a plan starts (`git stash create`, which snapshots the worktree without touching it) and
`--since <marker>` yields only that plan's changes.

Two subtleties the implementation had to handle:
- A stash commit does **not** capture untracked files, so the marker also records the untracked files
  that already existed. Without that list, files created by an earlier plan resurface in every later
  plan's diff — the same false positive, one level down. (Caught by testing the helper, not by review.)
- The implementer never runs `git add`, so files it **creates** are untracked and a plain `git diff`
  cannot see them at all. Whole controllers and test files could go unreviewed; the real run only
  avoided this by operator diligence, since nothing in the skill specified it. `plan-diff` always
  renders untracked files as new-file diffs, honouring `.gitignore`.

Scoping handles most of it; the reviewers are also told **which plans have already landed**, with the
rule that landed code is never scope creep but *is* reportable when it makes this plan's required
behaviour impossible at runtime. Re-use one marker for all rounds of a plan — re-marking between rounds
would drop the revisions made in response to blockers.

**Verify now has an exit.** It was the last review stage and terminated holding `code_review_final.md`
with nothing consuming the findings; implement only understood per-story plans. Three exits now:
`stage = done` when clean; otherwise compose a **remediation plan**
(`prompts/remediation_plan.md` -> `story-backend-implementation-plan-fix-NN.md`, P0/P1 only, disputed and
ratified items excluded, every task naming the finding it closes) and hand back to `/eureka:implement
--only-plans fix-NN`, which runs the normal implement->review loop; or stop for a human when findings are
disputed or a fix would change required behaviour. `verify_cycles` (task-only in `resolve-config`) caps
remediation at 2 cycles — if two rounds of fixes have not produced a clean review, another loop is not
the answer.

## Addendum (2026-07-28) — prompt/graph audit fixes

An audit of the 10 stage prompts against each stage's loop found four classes of gap; all fixed:

1. **Verify was half-specified.** The 4-phase deliberation shipped prompts for phases 1 and 3 only.
   Added `prompts/cross_read.md` (phase 2) and `prompts/approve_merged.md` (phase 4). Two design points
   worth preserving:
   - Cross-read carries an explicit **anti-capitulation rule** — never adopt a finding because the other
     reviewer raised it, never defend one because you raised it, and withdrawing your own is a *success*.
     Two models cross-reading otherwise drift toward agreement, which destroys the value of running two.
   - Phase-4 `BLOCKERS:` counts **document** defects, not code defects. A faithful `code_review_final.md`
     still lists P0 code findings; counting those would deadlock the approval loop.
   - Phase 4 must be fed **both** post-cross-read drafts: "invented finding" means traceable to *neither*
     draft, which a voter seeing only its own cannot check. (Caught by a live test — the first fixture
     omitted the second draft and the planted invented finding went undetected.)
2. **Prompts contradicted the multi-repo working set.** `implementer.md` still targeted a single
   `project_dir`; reviewers received a labeled per-repo diff without being told it was labeled. All now
   take a labeled working set and cite `<repo-label>:<file>:<line>`.
3. **Plan 0 is a pre-check, not an implementation target.** It is verified before the loop (met / unmet /
   cannot verify) and never dispatched to the implementer; unmet prerequisites stop the stage.
4. **Convergence.** Tech-design reviewers can now return `NEEDS USER INPUT` (the ASK USER node already
   existed — they simply could not reach it), so a design question only the owner can settle routes to the
   user instead of burning `max_rounds`. Both tech-design and implement now append **each reviewer's own
   prior review** from round 2 on; without it the "prior unresolved blockers keep their severity" rule in
   those prompts was unenforceable.

**Still open:** `NEEDS USER INPUT` for the *implement* stage would need a new ASK USER node in that loop
(tech-design and requirements already have one); deliberately deferred as a behavior change.

## Addendum (2026-07-27) — subagent orchestration + context injection (supersedes the #1 Roles model)

**Architecture (final).** The in-session Claude is a **lean orchestrator**; it never composes/reviews
inline. Per role it **dispatches a native Claude subagent** (the Agent tool, in parallel where roles are
independent) in isolated context. Each subagent, given its role model `agent_X_cmd`:
- if the model is a **Claude on the session account** → does the work **directly** (compose / implement /
  review / merge with its own tools);
- if **codex / antigravity / a different Claude account** → runs `run-model.sh --preset <agent_X_cmd>`,
  then **cleans + verifies** the output (strip CLI preamble; check every cited `file:line` against the real
  repo — this folds the old orchestrator "triage/verify" pass into the reviewer subagent).
The subagent **writes its own artifact** + `history/` snapshot and returns a short summary/verdict. The
orchestrator holds **paths + summaries, not full drafts/reviews**, and owns only: config, context
construction, user clarification, convergence, plan extraction, and `agora.json`/stage. This supersedes the
earlier "orchestrator vs author (inline-or-spawn)" text in every stage SKILL. Native-subagent parallelism
is now the default, not a deferred backlog item. `run-model.sh` is now invoked *from inside* worker subagents.

**Context injection (backlog #3 refined).** `bin/build-context` (ported from agora's `load_project_rules`,
`@include`-aware) assembles the labeled block per worker: `--standards` inlines the concise top-level `*.md`;
`--codebase-scan` inlines only `tech-design/codebase_scan.md`; `--discovery-menu` emits an **index** of
`discovery/**` (read on demand, not inlined) — heavy orientation is menu'd, not dumped, to fight drift.
Routing: reviewers get `--standards` (or `--codebase-scan` for tech-design); the Claude author additionally
gets `--discovery-menu`. Top-level = inline (enforceable), `discovery/` = menu (reference).

## Addendum (2026-08-06) — PROJ-57 retrospective, Tier 1–2

Seven findings from a full-run retrospective (`docs/temp/agent-retrospective-proj-57.md`), closed in
**both** pipelines (old `eureka:*` and spec-driven `eureka:sdd-*`):

1. **Verify-fix's analyst returns its analysis as final-message text, not a file write.** The harness
   blocks report-shaped file writes from subagents — hit twice composing this analyst before the
   pattern was recognized. The analyst now reasons and hands back its analysis in the reply; the
   orchestrator persists it verbatim to `outputs/artifacts/verify-fix/analysis.md`. Implementer
   subagents are unaffected and may still write `working_notes.md` directly.
2. **`reviewer-stats`'s filename contract widened, and it now reports its own coverage.** The old
   underscore-only match missed `review_c-raw.md` on the real run, hiding a real P1 inside a file the
   tool never counted. The contract is now `review_<a|b|c>.md` plus a `_`- or `-`-introduced variant
   suffix; anything else that merely looks like a review (`review*.md`, case-insensitive) is reported
   as an unrecognized review-like file — a WARNING in human output, `unrecognized` in JSON, and its own
   exit-5 condition under `--strict`, because an unrecognized file means the counts may be silently
   wrong. Human output also prints a coverage line (files found across rounds) plus per-round gap
   notes. Two new informational (never-gating) tails: **NEVER-APPROVES** (>=4 reviews, 0 approvals)
   and **THIN-APPROVAL** (an approval under 30% of that reviewer's own median review size). JSON gains
   `coverage`, `unrecognized`, `median_bytes`, `never_approves`, and `thin_approvals`.
3. **Subagent briefs are now fill-in-the-slot templates, backed by a durable standing-requirements
   file.** Freehand orchestrator prose was the traced cause of three injected errors in the retro run,
   including a P1 that recurred purely because a standing requirement was in one brief and silently
   dropped from the next — memory is not a carry-forward mechanism. The implement/sdd-implement SKILLs
   now carry an explicit implementer brief template (`{PLAN_OR_TASK_PATH}`, `{REPO_WORKING_SET}`,
   `{PRIOR_REVIEW_PATH}`, `{RATIFIED_AND_DEVIATIONS}`, `{STANDING_REQUIREMENTS}`, `{VERIFY_COMMANDS}`);
   verify-fix/sdd-verify-fix carry analyst and micro-fix templates. A slot may be filled with `none`
   but never silently omitted. `outputs/standing_requirements.md` is seeded at implement start with the
   cross-cutting duties every task must honor (formatter baseline, doc-sync duties, canonical test
   commands), is append-only as new duties surface, and is pasted verbatim into the
   `{STANDING_REQUIREMENTS}` slot of every implementer and micro-fix brief; verify-fix seeds it if
   missing.
4. **Mutation-proofing is now a standing implementer requirement.** For each guarantee an implementer
   claims, it must mutate the guard, confirm the pinning test **FAILS** under the mutation, revert, and
   record the mutation and its result in `working_notes.md` — scoped to the guarantees actually
   claimed, not exhaustive fuzzing. It falsified confident recommendations from every participant in
   the retro run, including the orchestrator, when a "pinned" behavior turned out untested.
5. **New `bin/context-audit` mechanically validates the project context library, wired into setup and
   both design stages.** `docs/agora/context/` is injected into every stage prompt as binding truth,
   and in the retro run it was wrong three times (a cited controller that does not exist, a line count
   off by 400, a mandated file the repo git-ignores) at a cost of three review rounds. The tool checks:
   path existence for backticked tokens containing `/`; line-count claims (`~N lines` / `(N lines)`)
   against `wc -l`, flagging >10% deviation; `path:N[-M][:col]` cites pointing beyond EOF; a mandate
   citing a git-ignored path; and staleness via a `.context-verified` stamp (written by `--stamp`,
   comparing its recorded sha to HEAD) — a corrupt or unreadable stamp is treated as "no stamp" plus a
   NOTE, never a crash. Exits 0 clean, 2 usage, 4 findings under `--strict`; a clean run prints an
   explicit confirmation line rather than leaving "clean" to be inferred from silence. `setup` runs it
   with `--stamp` after scaffolding or editing the library; both design stages run it with
   `--repo <project_dir>` before composing and are told not to cite flagged claims, with a carve-out to
   skip the step (exit 2) when the rules dir doesn't exist yet.
6. **A branch freshness gate at init/sdd-init/requirements/sdd-requirements.** Motivated directly by
   PROJ-57, where requirements were authored and approved on a tree 289 commits behind — expensive
   rework that two lines of shell would have prevented. Each stage resolves `git_base_ref` (via
   `resolve-config`), does a best-effort `git fetch`, then runs
   `git rev-list --left-right --count origin/<base>...HEAD` (falling back to `<base>...HEAD` without a
   remote), always reports ahead/behind, and — behind >= 30 — stops and asks the user to rebase/merge
   first or proceed on the stale tree; the choice is recorded either way.
7. **Remediation plans require a "Rejected alternatives" section.** Both `remediation_plan.md` prompts
   (verify-fix and sdd-verify-fix) now require, for every fix, at least two credible alternatives the
   plan did *not* take, each with a concrete, codebase-grounded reason it was rejected; "none
   considered" is unacceptable for a P0/P1 fix.

New tests: `test-context-audit.sh`, `test-brief-templates.sh`; `test-prompt-contract.sh` extended to
cover both suites' analyze/remediation/implementer prompts plus the context-audit wiring and the
freshness gates.

**Still open**, per the retrospective's §5 and the design doc scoped out of this pass: Tier 3 items
(plan-graph shared-state detection, phase-4 conditional skip, arbitration records, symbol anchors),
a `risk_tier` dial, and the old-pipeline backport of SDD's delta-discipline/known-state/scoped-re-verify
work. These need their own discussion before landing.
