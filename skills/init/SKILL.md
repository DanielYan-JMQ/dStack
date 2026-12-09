---
name: init
description: DEPRECATED (v1 SDLC, retired). Do NOT use for new work — use /eureka:sdd-* for one repo, /eureka:prd-* for several repos or a PM PRD. Kept only to finish features already on the v1 suite (scaffold a v1 workspace). Invoke explicitly as /eureka:init; no trigger phrases.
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


# agora-init — scaffold a Claude-native Agora feature workspace

Creates `docs/agora/<feature>/` in the current repo: the workspace where the Agora SDLC stage
skills read their inputs and write their outputs. **Scaffold-only** — it creates the folder tree,
config, and stage-input files, and does **not** call codex or run any review.

> **STATUS:** All stage skills exist and are wired: `/eureka:setup`, `/eureka:requirements`,
> `/eureka:tech-design`, `/eureka:implement`, `/eureka:verify`. `agora.json` ships every inheritable key
> empty and is resolved by `resolve-config` (task > project > default). Still open: the deferred
> cross-run memory system — see **TODO**.

## Arguments

`<feature-slug>` — e.g. `proj-16-22-24`. Slugify to lowercase kebab-case if the user gives prose.

## Flow

1. **Resolve the repo root** (git top-level of the current directory). Target dir = `docs/agora/<feature-slug>/`.
2. If the target already exists and is non-empty, **stop and ask** before touching it (don't clobber).
3. **Create the tree** (skip `memory/` — deferred until the memory system is designed):
   ```
   docs/agora/<feature>/
     inputs/
     outputs/implementation_plans/
     outputs/artifacts/{requirements,tech-design,implement,verify}/
     history/
   ```
   **No `.gitkeep` files.** The whole workspace is git-ignored (see below), so they would be ignored
   too and preserve nothing. The skills create every directory they need at run time.
4. **Render templates** from this skill's `templates/` into the target, substituting `{{FEATURE}}`
   with the slug:
   - `templates/README.md` → `docs/agora/<feature>/README.md`
   - `templates/agora.json` → `docs/agora/<feature>/agora.json`
   - `templates/inputs/*.md` → `docs/agora/<feature>/inputs/*.md`

### Branch freshness gate

`agora.json` now exists, so `git_base_ref` resolves — check the tree isn't already stale before the
feature's first stage does real work on it.

Resolve the base ref: `resolve-config --feature-dir docs/agora/<feature>` → `git_base_ref`
(task level is empty at this point, so this yields the project/default value). Then, per repo
in the working set:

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

5. **Refresh the preset table** in the scaffolded `README.md` so it reflects the presets the plugin
   currently provides: run `run-model.sh --list` (on PATH from the plugin's `bin/`) and replace the
   block between the `<!-- AGORA_PRESETS_TABLE ... -->` and `<!-- /AGORA_PRESETS_TABLE -->` markers
   with its Markdown-table output. (The template ships a current snapshot as a fallback, but always
   regenerate so the list can't drift from `presets.json`.)
6. **Show the resolved config**, don't just write the file: run
   `resolve-config --feature-dir docs/agora/<feature> --explain` (on PATH from the plugin's `bin/`)
   and show the table. The scaffolded `agora.json` ships every key **empty = inherit**, so this is
   the only way to see which models the feature will actually use and where each value came from
   (`task` / `project` / `default`). Only write a value into `agora.json` when the user wants to
   override *this* feature — project-wide changes belong in `docs/agora/agora.project.json`
   (`/eureka:setup`).
7. **Print next steps:** tell the user to fill `inputs/requirements.md`, then run the requirements
   stage (once `/eureka:requirements` exists).

### Next step

Once the workspace is scaffolded and the branch-freshness gate has been checked, tell the user
the exact next command (with the real feature name):
`/eureka:requirements <feature>` — paste the raw ask into `inputs/requirements.md` first.

## Git policy — `docs/agora/` is git-ignored

The agora workspace is **local working memory**, not tracked content. Before scaffolding:

1. Check whether it is already ignored: `git check-ignore -q docs/agora`.
2. If it is **not**, show the user the line and **ask before editing**, then append to the repo's
   `.gitignore`:
   ```
   # Agora SDLC workspace (local working memory)
   docs/agora/
   ```
3. If anything under it is **already tracked** (`git ls-files docs/agora`), say so plainly: adding a
   `.gitignore` entry does **not** untrack existing files — that needs
   `git rm -r --cached docs/agora`, which the user should run themselves.

Because the whole tree is ignored, state the consequences once (at `/eureka:setup`):
`docs/agora/context/` (shared coding standards) and `agora.project.json` (shared reviewer config) are
**not** shared with the team — each teammate runs `/eureka:setup` themselves — and `history/` is a
permanent record **locally only**. No `.gitkeep` files are created anywhere: they would be ignored too
and would preserve nothing.

## Conventions this scaffold encodes (learned from Agora)

- `outputs/*_final.md` — final deliverables (produced by the stage skills, NOT by init).
- `outputs/artifacts/<stage>/` — **working memory**: Claude's drafts + reviewer verdicts,
  overwritten each round.
- `history/<stage>/round-NN/` — **permanent record**: write-once per-round snapshots.
- `agora.json` names the reviewers via `agent_b_cmd` (+ `agent_c_cmd` for the 3-agent stages);
  models are invoked by CLI via `run-model.sh` (not the standalone `codex-review` skill).
- **Config is a 3-level cascade** — task (`docs/agora/<feature>/agora.json`) → project
  (`docs/agora/agora.project.json`) → the plugin's built-in defaults. A key that is `""` / `[]` /
  `null` / absent **inherits**; a key with a value **overrides**. Never read `agora.json` directly to
  decide a model — always resolve with `resolve-config`, which is the single source of truth for the
  defaults (`resolve-config --defaults`). `feature` and `stage` are task-only and never inherited.

## TODO — owner input pending

- ~~`git_base_ref`~~ — decided: it is a **project-level** setting (`agora.project.json`, via
  `/eureka:setup`) with a built-in fallback; new features inherit it like every other key.
- **Memory system** — cross-run memory (no `memory/` folder yet).
- **README STEPS** — refine as each stage skill lands.
