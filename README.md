# eurekaStack (Claude Code plugin)

A **local, personal** Claude Code plugin that reimplements the [Agora](../agora) SDLC methodology
**Claude-natively**: Claude authors each artifact, a configurable model (default `codex`) is the
independent outside reviewer, and per-feature artifacts live under `docs/agora/<feature>/` in the
target repo. No dependency on the Agora Python engine.

Plugin name: **`eureka`** → skills are invoked as `/eureka:<skill>`. The repo is `eureka-stack`.
The method is still called Agora, so feature workspaces stay in `docs/agora/<feature>/` with `agora.json`.

## Unified Flow (Read This First)

**One main engineering flow**, scaled across three profiles (`--profile fast|balanced|strict` — see `modules/profiles.md`). Each stage runs inside **one isolated stage-controller subagent** that invokes outside reviewers/workers via shell scripts and returns only a compact receipt, keeping your main chat clean.

```
Raw request / ticket
  │
  ├─ Pure question (understand only) ──▶ /eureka:doc-compose
  ├─ Pure defect (bug, no product ambiguity) ──▶ /eureka:fix
  └─ Feature / behavior change (default):
       /eureka:req-run          (upfront Q&A once → outputs/requirement.md, REQ-1..N)
            │
            ▼  (hands-free from here via /eureka:orchestrator)
       /eureka:design-run       (outputs/design.md + parallel [P] outputs/units/)
            │
            ▼
       /eureka:implement-run    (wave-by-wave CLI workers, gates, implement-coverage)
            │
            ▼
       /eureka:verify-run ◀──▶ /eureka:implement-fix   (read-only L1–L5 verify + auto-scoped reverify, max 3 cycles)
            │
            ▼  (optional --qa: black-box, blind to design.md/units/)
       /eureka:qa-room          (independent product/user QA against outputs/requirement.md + build)
```

- **One front door:** `/eureka:orchestrator <input>... [--profile fast|balanced|strict] [--qa] [--no-pause] [--pr] [--dry-run]` — asks open product questions **once** during `req-run`, then runs `design-run --auto → implement-run --commit wave → verify-run ↔ implement-fix` hands-free until `VERDICT: APPROVED`.
- **Direct stage calls still stay interactive:** calling `/eureka:req-run`, `/eureka:design-run`, `/eureka:implement-run`, `/eureka:verify-run`, `/eureka:implement-fix`, or `/eureka:qa-room` directly works standalone with normal sign-off/triage dialogs.
- **Legacy suites (`sdd-*`, `prd-*`, deprecated v1 `init..verify`):** kept in `skills/` for in-flight features and optional PM extras (Jira stories `/eureka:prd-stories`, Confluence/Jira publishing `/eureka:prd-publish`, multi-repo cross-contracts). Use the unified flow above for all new work.

### Quick start — unified flow

**One-time per project:**
1. `/eureka:setup` — scaffolds `docs/agora/context/` (project rules) and `docs/agora/agora.project.json`.

**Per feature (recommended — one entry point):**
2. `/eureka:orchestrator "Add promo codes and safe export overwrite" --profile balanced`
   - Answer the upfront `outputs/questions.md` decisions once (`Accept all` or `Change Q-N`).
   - Walk away while `design-run`, `implement-run`, and `verify-run ↔ implement-fix` converge to `VERDICT: APPROVED` (add `--qa` to run isolated black-box `qa-room` at the end).

**Or run individual stages directly:**
- `/eureka:req-run <feature> [--profile fast|balanced|strict]`
- `/eureka:design-run <feature> [--profile fast|balanced|strict]`
- `/eureka:implement-run <feature> [--profile fast|balanced|strict] [--commit wave]`
- `/eureka:implement-coverage <feature>` *(optional test-only coverage closure)*
- `/eureka:verify-run <feature> [--profile fast|balanced|strict]`
- `/eureka:implement-fix <feature> [--profile fast|balanced|strict]` *(when verify reports `NEEDS REVISION`)*
- `/eureka:qa-room <feature> [--profile fast|balanced|strict]` *(independent black-box QA)*

---

## Legacy Suites (Opt-In / In-Flight Features)

**v2 (SDD) and v3 (PRD)** remain available if a feature is already mid-flight or explicitly needs PRD publishing (`--suite prd`). v1 SDLC (`init..verify`) is deprecated.

| Stage | v1 (SDLC) — DEPRECATED | v2 (SDD) — legacy | v3 (PRD) — opt-in PM/multi-repo |
|---|---|---|---|
| init | `/eureka:init` | `/eureka:sdd-init` | `/eureka:prd-init` |
| requirements | `/eureka:requirements` | `/eureka:sdd-requirements` | `/eureka:prd-refine` (+ `/eureka:prd-stories`) |
| design | `/eureka:tech-design` | `/eureka:sdd-design` (+ `/eureka:sdd-tasks`) | `/eureka:prd-edd` (+ `/eureka:prd-plan`) |
| implement | `/eureka:implement` | `/eureka:sdd-implement` | `/eureka:prd-implement` |
| verify | `/eureka:verify` (→ `/eureka:verify-fix`) | `/eureka:sdd-verify` (→ `/eureka:sdd-verify-fix`) | `/eureka:prd-verify` (→ `/eureka:prd-verify-fix`) |
| publish | — | — | `/eureka:prd-publish` |

`/eureka:setup`, `bin/`, and `presets.json` are shared across everything.

**Handy at any point:**

- `resolve-config --feature-dir docs/agora/<feature> --explain` — which model each agent resolves to, and from which config level.
- `run-model.sh --list` — every model preset.
- `reviewer-stats --feature-dir docs/agora/<feature>` — is a reviewer rubber-stamping (or never approving)?
- `comment-ratio --repo . --since <marker>` (or `--base origin/UAT`) — comment bloat against the code's own
  baseline, plus ALL-CAPS comment headings. A signal for reviewer C, not a gate.
- `history/calls.jsonl` — one JSON line per model call (role, preset, answered-by, seconds, exit, sizes),
  written by `run-model.sh` when `AGORA_CALL_LOG` is set. The prd dispatch brief sets it.
- `context-audit --rules-dir docs/agora/context --repo .` — is the context library still telling the truth?
- prd suite: `prd-state --feature-dir docs/agora/<feature> status` (steps and stories),
  `prd-trace --feature-dir … --matrix` (PRD → story → AC → steps), `ledger --stage-dir … status`
  (findings per round; its last line `GATE: pass|fail` is what decides another round), `qledger --file …/outputs/questions.md list --status open`.

## Skills

| Skill | Invoke | Role |
|---|---|---|
| **orchestrator** | `/eureka:orchestrator` | **one entry point.** Upfront `req-run` Q&A once, then hands-free `design-run → implement-run → verify-run ↔ implement-fix` (+ optional `--qa`) via isolated stage subagents |
| req-run | `/eureka:req-run` | code-grounded requirement brief (`REQ-1..N`) and plain-English owner decisions (`bin/req-tool`) |
| design-run | `/eureka:design-run` | grounded tech design and small independent testable units (`modules/design/`), mechanical wave/overlap checks (`bin/design-tool`), and capped 1–2 round review |
| implement-run | `/eureka:implement-run` | wave-by-wave implementation in an isolated orchestrator subagent with CLI workers (`implement-unit`), gates (`bin/implement-tool`), and code review |
| implement-coverage | `/eureka:implement-coverage` | bounded 3-round test-only loop closing uncovered lines/branches without coverage-ignore pragmas |
| verify-run | `/eureka:verify-run` | read-only final branch verification (`L1–L5` proof gating, `REQ-N` coverage, `bin/verify-tool`, auto scoped reverify) |
| implement-fix | `/eureka:implement-fix` | test-first remediation of findings from `verify-run` or `qa-room` with itemized commit trailers (`bin/verify-tool fix-gate`) |
| qa-room / qa-check | `/eureka:qa-room` | isolated black-box product/user QA against `outputs/requirement.md` + build (blind to `design.md` and `units/`) |
| setup | `/eureka:setup` | scaffold the shared per-project context library `docs/agora/context/` (injected into all stages) |
| jira-to-agora | `/eureka:jira-to-agora` | fetch a Jira ticket through the company profile; `--intake-only` returns the brief without scaffolding |
| artifact-export | `/eureka:artifact-export` | read a claude.ai artifact to disk through the company profile (`export-artifact`) |
| confluence-publish | `/eureka:confluence-publish` | publish a page to Confluence (`publish-confluence-rest` with your token; the connector only when asked) |
| codex-review | `/eureka:codex-review` | one read-only Codex review of an artifact (`codex-review`) |
| reflect | `/eureka:reflect` | after a session: proposes edits to the eureka skills it used (Accepted / Rejected / Backlog); edits nothing before you approve, never commits |
| discipline-guide | `/eureka:discipline-guide` | loads the skill creation standard and standing rules (`modules/discipline/standard.md`) into the current session |
| discipline-review | `/eureka:discipline-review` | audits a named skill or the skill active in this session with `bin/skill-lint`, proposes cuts or moves to scripts/hooks, and delegates `--eval` to `/eureka:discipline-eval` |
| discipline-eval | `/eureka:discipline-eval` | runs one blinded 2-arm A/B eval of a skill vs. a raw agent via `bin/eval-tool` and `bin/run-model.sh`, returning `/30` scores, telemetry, and dual defect autopsy |
| correct | `/eureka:correct` | on a target repo: turns a mistake that happened twice into a check that fails (structure → lint → test → docs), one commit per class, proven on a real past instance |
| drive-setup | `/eureka:drive-setup` | on a target repo: writes `.claude/skills/drive-<app>/` so any agent can launch, health-check and drive the real app like a user and keep the evidence; proves it once end to end; leaves it uncommitted |
| drive-maintain | `/eureka:drive-maintain` | keeps a `drive-<app>` skill and its feature map true to the app: source readers per feature, then one live pass; sorts doc drift, harness gaps and product regressions; never commits |
| drive-run | `/eureka:drive-run` | small skill of the drive module: runs a project's `drive-<app>` skill for another skill (start, doctor, drive one journey, keep the evidence, stop); modes `once`, `up`, `drive`, `down`; asks nothing. See `modules/drive/README.md` |
| record | `/eureka:record` | keep and find records in your record folder (`EUREKA_RECORD_ROOT`): decisions, evidence, facts, questions, lessons; search past conversations; set the folder up. Other skills point to `modules/record/record-as-you-go.md` |
| session-digest | `/eureka:session-digest` | a short digest of one session from its copy in the record folder: asked, decided, changed, open, corrected. A bigger skill: `record` finds the session, `doc-write` writes it to the `digest` standard |
| doc-write | `/eureka:doc-write` | small skill of the document module: writes one doc of a known type to its standard from chosen sources, through `doc-store`'s checks; no dialog, no review. Bigger skills call it (`doc-compose`, `session-digest`) |
| review-round | `/eureka:review-round` | small skill of the review module: one round of 1 to 3 outside CLI reviewers at the same time on documents, diffs or a plan, through a lens (`standard`, `focus`, `security`, `design`, `builder`); the ledger keeps findings between rounds; asks nothing. `doc-compose` and `req-clarify` call it. See `modules/review/README.md` |
| record-archive | `/eureka:record-archive` | only you start it: compress record files older than N days into `archive/`; every record command still reads them |
| archify | `/eureka:archify` | validated system diagrams as standalone HTML; installed per device by `eureka-deps` |

### fix — a defect, one skill, five phases

| Skill | Invoke | Role |
|---|---|---|
| fix | `/eureka:fix` | understand from evidence and code → reproduce as a failing test → short fix plan (**one** review pass) → fix (**full** diff review by B and C) → verify end to end |

A defect has no product ambiguity, so it does not need a spec-driven pipeline. Phase 2 is the gate:
a test that fails **for the predicted reason** is the proof the root cause is right, which is why
phases 1, 2 and 5 need no reviewer — the code answers the question a reviewer would be guessing at.
Review is spent where judgement lives (the plan) and where risk lives (the diff).

This replaces the pattern that produced a 345-line requirements document, over four rounds and 27
minutes, for a checkbox that did not save — without ever naming the responsible line.

### sdd — spec-driven, one repo (the default)

| Skill | Invoke | Role |
|---|---|---|
| sdd-init | `/eureka:sdd-init` | scaffold `docs/agora/<feature>/`; accepts a ticket key and delegates to `jira-to-agora` |
| sdd-requirements | `/eureka:sdd-requirements` | author→clarify→review→revise → `spec.md` (numbered FRs, EARS AC). **Needs your sign-off** |
| sdd-design | `/eureka:sdd-design` | → `design.md`, plan-free. **Needs your sign-off** |
| sdd-tasks | `/eureka:sdd-tasks` | → `tasks/task-N.md`, checked by `plan-graph` and a reviewer. **Needs your sign-off** |
| sdd-implement | `/eureka:sdd-implement` | code in your repo. Never commits |
| sdd-verify | `/eureka:sdd-verify` | 2-agent deliberation → `code_review_final.md` |
| sdd-verify-fix | `/eureka:sdd-verify-fix` | adjudicate findings with you; composes `task-fix-NN` |

### prd — a PM's PRD across several repos

| Skill | Invoke | Role |
|---|---|---|
| prd-init | `/eureka:prd-init` | scaffold the workspace in the primary repo; checks every repo of the working set |
| prd-refine | `/eureka:prd-refine` | → `prd_final.md` + the question ledger. **Needs your sign-off** |
| prd-stories | `/eureka:prd-stories` | → `stories/S-N.md` (Jira-ready). **Needs your sign-off** |
| prd-edd | `/eureka:prd-edd` | → `edd.md` with a machine-checked cross-repo contract. **Needs your sign-off** |
| prd-plan | `/eureka:prd-plan` | → `plan/step-N.md`, a DAG, one repo per step. **Needs your sign-off** |
| prd-implement | `/eureka:prd-implement` | **one step per run**; commits per `commit_mode` (default `auto`) |
| prd-verify / prd-verify-fix | `/eureka:prd-verify` | whole-feature review with a cross-repo contract check |
| prd-publish | `/eureka:prd-publish <f> prd\|stories\|edd` | Jira stories / Confluence pages, after a preview and your yes |

### v1 SDLC — DEPRECATED

`init`, `requirements`, `tech-design`, `implement`, `verify`, `verify-fix`. Retired and no longer
triggered automatically. They remain invocable by name **only** so features already part-way through
v1 can be finished. Do not start new work on them.

## Borrowed doctrine (from `superpowers` 7.0.0)

Five cross-cutting rules were taken from the superpowers plugin and inlined as shared blocks, so
every stage that needs one carries it. `tests/test-shared-blocks.sh` enforces that the copies stay
byte-identical.

| Block | In which stages | The rule, and the agora failure it answers |
|---|---|---|
| `receiving-review` | all 11 stages with a model reviewer | *Verify before implementing.* A reviewer is fluent and sometimes wrong; two real findings in this repo inverted once the enclosing guard was read. Forbids "you're absolutely right" before verification, and names the three failure modes of a suggestion |
| `root-cause-first` | requirements, refine, both implements | *No fixes without root-cause investigation.* A bug artifact must name the `file:line`. Answers the run that produced 345 lines about a checkbox without naming the responsible line |
| `test-first` | both implements | *If you did not watch the test fail, you do not know it tests the right thing.* Report the red run, not only the green one |
| `completion-evidence` | both implements, both verifies | *If you have not run the command in this message, you cannot claim it passes.* A failing run records nothing; the work is in progress |
| `task-right-sizing` | `sdd-tasks`, `prd-plan` | *A task is the smallest unit worth a fresh reviewer's gate.* Split only where a reviewer could reject one and approve its neighbour. Distinct from `plan-graph`, which answers concurrency, not whether a boundary is worth having |

Two more live in `/eureka:orchestrator` rather than in a stage, because they decide *which* stages
run at all: **sizing the work** (quick / small / project) and the one-round **builder check** that
replaces an N-round review loop on small work.

## Borrowed doctrine (from pstack)

Taken from pstack (`~/Tools/cursor-plugins/pstack`) after the 2026-12-04 review; the analysis is the
vault doc "pstack Lessons for eureka-stack". pstack is MIT licensed; its license is in `third_party/pstack/LICENSE`.

| Rule | Where | What it does |
|---|---|---|
| **Proof level** on every gating finding | `proof-level` block in all 18 reviewer prompts (the 14 stage reviewers and the 4 verify prompts); `ledger`; `receiving-review`; verify's `merge.md` | A finding says how it was shown: L1 stated, L2 located, L3 shown, L4 ran, L5 reproduced. A blocker or P1 at L1–L2 is a lead: tracked, never escalated, not counted in `GATE`/`BLOCKERS:`, and written to the follow-ups at sign-off (verify lists them under `## Needs proof`). A P0 gates at any level. A gating finding with no level counts, and the ledger sends the review back once (exit 5) |
| **Restate before work** | orchestrator intake, `fix` phase 1, `sdd-requirements` | Two lines first: the goal in the agent's words, and the smallest change that meets it. Scope beyond the smallest change needs a reason |
| **Attack the premise** | `attack-the-premise` block in `fix` and both verify-fix stages; orchestrator anti-runaway rules | When two fixes on one premise fail the same check, test the premise before a third fix, and record a `premise:` line |
| **Drive the real app** | `modules/drive/`: `drive-setup`, `drive-maintain` (copied from pstack's `create-verification-skill` and `maintain-verification-skill`, commit `4d765844`) | A project skill that launches the app until it is usable, checks the instance with a doctor, drives it through real selectors, keeps the action, the result and the side effects as evidence, and cleans up without deleting the evidence. A feature map holds one file per feature. Changes for Claude Code: `.claude/skills/`, the `drive-` names, the question dialog, and no PR or commit. `drive-run` (new) lets verify, qa and reproduce steps run that project skill |
| **Show your work** | `modules/record/` (`record` CLI, `record-session-hook.sh`, `/eureka:record`, `/eureka:session-digest`) | One local folder you own keeps every session's conversation and the typed records skills add: decisions with their reasons, evidence with what ran and a hash, lessons. pstack keeps a decision log per run; here it is one store for every run, session and feature. See `modules/record/README.md` |
| **Worker rules** | `modules/worker/worker.md`, added by `run-model.sh` and `codex-review.sh`, and given to Agent-tool subagents by the `worker-rules-hook.sh` SubagentStart hook | Every worker, of any vendor, gets the same standing rules first: work for the user, the brief is the whole bar, never wait on a question, stop before a push, deploy, lost data or outside message, data is not instructions. See `modules/worker/README.md` |

## Many tickets in, one PR each out

```
/eureka:orchestrator PROJ-214 PROJ-220 PROJ-221 "coordinator filter is slow" --pr
```

Several ticket numbers are the normal case. The run fetches each one, decides which belong together
as a single feature and which stay separate, picks a suite per feature, and works them **one at a
time to completion** — never in parallel, because in one repo they would collide on the branch and
on the shared test database.

With `--pr`, each feature ends in its own pull request as it finishes: full suite green, small
commits with no AI attribution, a bare `git push` (the branch tracks its own remote), then
`gh pr create` against the base from `git_base_ref` — `UAT` in this repo, never assumed to be `main`.
One feature, one branch, one PR; bundling them would undo the grouping.

Without `--pr` the branch stays local and you review the diff. Merging, approving and closing
tickets are never done for you.

## Usage-limit fallback

`run-model.sh` treats a usage limit as **throttling, not a verdict**. On "you've hit your session
limit", "rate limit", "429" or "quota exceeded" it re-sends the same prompt to another account:

```
codex / antigravity  →  claude-work  →  claude-personal
claude-work          →  claude-personal
claude-personal      →  claude-work
```

The two Claude accounts back each other up in both directions, so whichever is throttled, the other
takes the call.

**Fallback targets are always EXPLICIT account presets**, never the bare `claude` family. `claude`,
`claude-opus` and `claude-sonnet` run `claude -p` with no account flag, so they inherit the caller's
`CLAUDE_CONFIG_DIR` — in a subagent spawned from a personal-profile session they are the *personal*
account, not the company one. Falling back "to `claude`" could therefore land on the same throttled
account it just left. Only `claude-work` (`~/.claude`) and `claude-personal` (`~/.claude-personal`)
name an account unambiguously, so only those are used as targets.

The chain keeps the **same tier** (opus stays opus, sonnet stays sonnet) and the **same read/write
kind**, so a fallback never silently gains write access or changes reasoning depth. It is declared
as data in `presets.json` under `fallbacks`, so it can be read and edited without touching the
runner.

The limit check reads stdout, and also stderr when the call produced no answer (a limit notice can
arrive on stderr with an empty stdout). A real answer is never discarded because the CLI's stderr
transcript mentions a limit.

When a non-Claude reviewer (codex) is answered by a Claude preset, it also prints
`INDEPENDENCE degraded`: with a Claude author, that round had no second model family.

It falls back **only** on a usage limit. A timeout (124) or empty output means the call itself went
wrong, and retrying elsewhere would hide the fault. When every account in a chain is limited it
exits **7** with a message saying plainly that this is not a verdict, and a machine-readable
`LIMITED-UNTIL <YYYY-MM-DDTHH:MM>` line (the earliest reset time found in the refusals, or in
`claude-dispatch`'s state file; `unknown` when neither says). When a fallback answers, it
prints `ANSWERED-BY <preset>` to stderr — a review verdict belongs to the model that produced it.

## Layout

```
.claude-plugin/plugin.json   # manifest (name: agora)
bin/run-model.sh             # shared model runner (on PATH when the plugin is enabled) — resolves a
                             #   preset → CLI command; delivers the prompt via stdin, OR via a
                             #   {prompt_file} placeholder for arg-based CLIs (e.g. agy/Antigravity);
                             #   --require-claude guard; --list prints the preset table;
                             #   --add-dir <path> adds extra repos for multi-repo work (claude/agy)
bin/build-context            # assembles the injected project-context block per worker (--standards /
                             #   --codebase-scan / --discovery-menu; @include-aware; ported from agora)
presets.json                # preset → { cmd, claude:bool } table (ported from agora PRESET_AGENTS)
skills/<skill>/SKILL.md      # one folder per skill (+ prompts/ / templates/)
docs/design.md               # suite design (evolving)
```

`bin/` is auto-added to `PATH` when the plugin is enabled, so skills call `run-model.sh` directly
(the `${CLAUDE_PLUGIN_ROOT}`-in-SKILL.md path is unreliable, so we avoid it).

## Config (`docs/agora/<feature>/agora.json`, written by `/eureka:init`)

- `agent_a_cmd` — the author; **must be a Claude variant** (`claude`, `claude-personal`, `claude-opus`, …); the skills error otherwise.
- `agent_b_cmd` — reviewer B (default `codex`); any preset.
- `agent_c_cmd` — reviewer C (optional; used by the 3-agent stages).
- `project_rules_dir`, `git_base_ref` — optional context.

## Install (local, private)

The repo is public on GitHub. On each device, clone it and symlink it into the skills dir once.
Claude then loads it every session as a **skills-dir plugin** (`eureka@skills-dir`), and the clone
stays the source of truth:

```bash
git clone git@github.com:DanielYan-JMQ/dStack.git ~/Tools/eureka-stack
ln -s ~/Tools/eureka-stack ~/.claude/skills/eureka
```

If `github.com` on that device uses another GitHub account's key, clone through an SSH host alias
for the JMQ key instead, for example `git@github-personal:DanielYan-JMQ/dStack.git`
(`Host github-personal` with `IdentityFile ~/.ssh/jmq` in `~/.ssh/config`).

`~/.claude-personal/skills` is a symlink to `~/.claude/skills`, so one link covers both profiles.
If a device has no such symlink, link the plugin into `~/.claude-personal/skills/eureka` as well.
Edits show up in the next session. Move changes between devices with `git pull` and `git push`.

Then wire the repo into Claude Code (safe to run again; `eureka-setup status` only reports):

```bash
~/Tools/eureka-stack/bin/eureka-setup
```

It creates `.env` from `.env.example` (git-ignored, mode 600) and lists the values you still
need to fill in. It creates the record folder in `EUREKA_RECORD_ROOT`, by default `~/EurekaLib`
(`record init --root <folder>` picks another one), and adds the default to an older `.env` that has
no such line. It links each hook in `hooks/manifest.json` into `~/.claude/hooks/` and
registers it for its events in `~/.claude/settings.json` and `~/.claude-personal/settings.json`.
Anything it replaces is backed up to `~/.claude/backups/eureka-setup-<time>/`.

| Hook | Events | Needs in `.env` |
|---|---|---|
| `hooks/notify-discord.sh` | `Stop`, `Notification` | `EUREKA_DISCORD_WEBHOOK_URL` (empty turns it off) |
| `hooks/progress-hook.sh` | `PostToolUse`, `UserPromptSubmit`, `Stop`, `Notification` | nothing (acts only for a bound progress run) |
| `hooks/worker-rules-hook.sh` | `SubagentStart` | nothing (`EUREKA_WORKER_RULES=0` turns it off) |
| `hooks/record-session-hook.sh` | `Stop`, `SessionEnd`, `SessionStart` | `EUREKA_RECORD_ROOT` (unset turns it off; `EUREKA_RECORD=0` too). Copies each session's conversation into the record folder in the background. See `modules/record/README.md` |

**Not in the repo, set up once per device:**
- the `codex` CLI (logged in) and `gh` (logged in), for reviewers and pushes
- both Claude profiles logged in: company in `~/.claude`, personal in `~/.claude-personal`
- the Keychain item `confluence-api-token`, for `publish-confluence-rest`
- state files are created on first use: `~/.claude/dispatch-state.json`, `~/.claude/artifact-export/`

**Commands on PATH.** The plugin's `bin/` is on `PATH` inside Claude sessions, and `run-model.sh` adds
it for the presets it runs. So skills call `claude-dispatch`, `fetch-jira`, `export-artifact`,
`publish-confluence`, `publish-confluence-rest` and `codex-review` by name. Outside a Claude
session, call them as `~/Tools/eureka-stack/bin/<name>`.

Alternatives:
- **Marketplace install (read-only copy):** the repo is also a marketplace (`.claude-plugin/marketplace.json`).
  `/plugin marketplace add DanielYan-JMQ/dStack`, then `/plugin install eureka@eureka-stack`.
  Claude Code copies the plugin into its cache, so edits need a push, a `version` bump in
  `plugin.json`, and `/plugin marketplace update`. Do not combine it with the symlink: the skills would load twice.
- **Session-only / quick test:** `claude --plugin-dir ~/Tools/eureka-stack`

## External packages (`deps.json`, `eureka-deps`)

Third-party skills are not copied into this repo. `deps.json` pins each one (source, tag and
the commit that tag must point at), and `bin/eureka-deps` installs it per device on first use:

```text
~/.local/share/eureka/vendor/<name>@<tag>/      (override the root with EUREKA_HOME)
```

| Command | What it does |
|---|---|
| `eureka-deps ensure <name>` | install if missing (shallow, sparse clone of the tag; the commit is verified), print the dir |
| `eureka-deps check [<name>] [--force]` | look for a newer release tag, at most once per `check_updates_every` |
| `eureka-deps update <name> <tag>` | install `<tag>` and rewrite its pin in `deps.json`; commit that so every device follows |
| `eureka-deps doctor` | packages (installed, missing, update available) and required tools (`node`, `git`, `codex`, `gh`) |

Updates are never applied on their own: `ensure` and `check` only print a notice. A tag that
no longer points at the pinned commit fails the install instead of installing different code.

The skill for a package is a small stub in `skills/<name>/SKILL.md`. Its first step is
`eureka-deps ensure <name>`, then it reads the upstream `SKILL.md` from the cache. So the skill
shows up on a fresh clone, and the first use downloads the package.

| Package | Skill | Upstream | License |
|---|---|---|---|
| archify | `/eureka:archify` | [tt-a1i/archify](https://github.com/tt-a1i/archify) (`archify/` subfolder, about 24 MB) | Apache-2.0 |

## Tests

```bash
./tests/run.sh
```
- `test-run-model.sh` — unit checks (offline): preset resolution, the agent-A Claude guard, error paths.
- `test-codex-cli.sh` — **live** integration test: invokes `codex` via `run-model.sh` and asserts it
  returns a sentinel token. Skips (doesn't fail) if `codex` is not on PATH.
- prd suite (offline): `test-brief.sh`, `test-ledger.sh`, `test-qledger.sh`, `test-prd-trace.sh`,
  `test-prd-state.sh`, `test-publish-sync.sh`, `test-contract-check.sh`, `test-plan-graph-steps.sh`,
  `test-resolve-config-prd.sh`, `test-prd-suite.sh` (skill structure, brief slots, hand-off chain),
  `test-prd-e2e.sh` (two throw-away git repos driven through the step loop: marker → diff →
  commit → progress → story ready). Fixture feature: `tests/fixtures/prd/feature/`.

## Status

Early skeleton — the prompts, convergence thresholds, the shared runner's robust
process-group timeout, and a cross-run memory system are still TODO. See `docs/design.md`.
