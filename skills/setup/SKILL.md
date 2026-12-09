---
name: setup
description: Use once per project to scaffold the shared Agora project-context library at docs/agora/context/ — coding standards, architecture, testing, API conventions, a codebase-scan guide, and a discovery/ folder — which the /agora stage skills inject as project rules. Invoked as /eureka:setup. Triggers on "agora setup", "set up the agora project context", "create the project context/rules for agora".
---

# setup — scaffold the shared project-context library

Creates `docs/agora/context/` in the current repo: the **per-project** context that every feature shares.
The stage skills **inject** it (as project coding standards / codebase-scan guide / discovery), so every
requirements → tech-design → implement → verify run is grounded in your project's conventions and the B/C
reviewers enforce them.

> **Scaffold-only** — creates the fixed structure with stub content + a README; runs no model.
> The stub docs are placeholders for you to fill with your real project conventions.

## What it creates

```
docs/agora/context/
  README.md                     # what each file is + the injection rules
  architecture.md               # framework, layering, response envelope, key invariants
  testing.md                    # test layout & standards the reviewers enforce
  api.md                        # API / OpenAPI conventions (where the spec lives, how it's kept in sync)
  tech-design/codebase_scan.md  # the ONLY context injected during /eureka:tech-design
  discovery/                    # heavy orientation (architecture overviews, module inventories)
  <anything>.md                 # add arbitrary project-specific docs; ALL top-level *.md get injected
  repos/<label>/                # prd suite, several repos: per-repo rules (e.g. repos/backend/,
                                #   repos/frontend/) — *.md injected with `build-context --repo <label>`,
                                #   repos/<label>/codebase_scan.md with `--codebase-scan --repo <label>`
```

**Several repos (prd suite).** When the project spans repos (a Laravel backend and a React frontend),
ask for the working set once — a label, a path and a base branch per repo, the current repo first —
and write it as `repos` in `agora.project.json`. Then create `repos/<label>/` for each label with a
`standards.md` stub (formatter, lint and test commands, layering, naming) and a `codebase_scan.md`
stub. A step in the frontend then gets the React rules, and a backend step the Laravel rules; the
top-level files hold what is true for every repo (the API contract conventions, auth, i18n). Ask for
the Jira project key and the Confluence space key + parent page id too, and write them as
`"jira": {"project_key": …}` and `"confluence": {"space_key": …, "parent_page_id": …}`.

## Project-wide config (`docs/agora/agora.project.json`)

Besides the prose library, this skill scaffolds **`docs/agora/agora.project.json`** — the **middle
level of the config cascade**:

```
task      docs/agora/<feature>/agora.json      (per-feature overrides)
   ↓ falls back to
project   docs/agora/agora.project.json        (THIS FILE — project-wide defaults)
   ↓ falls back to
default   the plugin's built-in defaults       (`resolve-config --defaults`)
```

Set here whatever holds for the **whole project** — typically the reviewer models (`agent_b_cmd`,
`agent_c_cmd`), `repos` / `git_base_ref`, and `max_rounds`. Any key left empty (`""`, `[]`, `null`,
or absent) falls through to the built-in default. `feature` and `stage` are per-feature only and are
ignored here. New features then inherit automatically — `/eureka:init` scaffolds every key empty.

Resolution is done by **`resolve-config`** (on PATH from the plugin's `bin/`), never by hand:

```
resolve-config --feature-dir docs/agora/<feature> --explain    # effective value + winning level
resolve-config --defaults                                      # the built-in fallbacks
```

## Injection rules (how the stages consume it)

`project_rules_dir` points at this dir and is itself part of the cascade — set it once here rather
than per feature (`resolve-config --defaults` shows the built-in fallback). Then:

| Stage | Injected |
|---|---|
| requirements, implement, verify | **all top-level `*.md`** → "## Project Coding Standards" |
| tech-design | **only** `tech-design/codebase_scan.md` → "## Codebase Scan Guide" (full standards would bloat the design phase) |
| requirements + tech-design | **`discovery/`** → "## Project Architecture & Discovery" (heavy orientation; NOT injected into implement/verify, to keep them lean) |

Write these from the **reviewer's point of view** — every standard you state becomes something reviewers
B/C will enforce. Keep them concrete and verifiable. Rule files may use `@include /absolute/path.md`.

## Flow

1. Resolve the repo root. Target = `docs/agora/context/`.
2. If it exists and is non-empty, **ask** before touching it (don't clobber).
3. Create the tree above (no `.gitkeep` — the workspace is git-ignored, see below), render the
   template stubs.
4. **Audit what you scaffolded.** Run `context-audit --rules-dir docs/agora/context --repo . --stamp`
   (on PATH from the plugin's `bin/`). Fix any findings before finishing — the context library is
   injected into every stage prompt as binding truth, and the PROJ-57 record shows a context doc citing
   a controller that did not exist, costing three review rounds. Re-run with `--stamp` after any later
   edit to the context docs.
5. Render `templates/agora.project.json` → `docs/agora/agora.project.json` (**do not overwrite** an
   existing one — if it is already there, show its resolved values and leave it alone). Ask the user
   which reviewer models, `repos`, and **`git_base_ref`** (the branch reviews diff against — usually the
   repo's main/trunk branch, e.g. `origin/UAT` here; there is a built-in fallback, but a project whose
   trunk differs must set it) should be project-wide, and write those; leave everything else empty so
   it inherits. New features scaffold every key empty, so they pick these up automatically.
6. **Verify the cascade** on any existing feature:
   `resolve-config --feature-dir docs/agora/<feature> --explain` — confirm each key's `source`
   column is what the user expects. If a feature's `agora.json` still hardcodes values from an older
   scaffold, point that out: those shadow the new project defaults, and blanking a key there makes it
   inherit again.
7. Print next steps: fill `architecture.md` / `testing.md` / `api.md` / `tech-design/codebase_scan.md`,
   add any project-specific docs, then run the stages.

### Next step

Once the context library is scaffolded and audited clean, PRINT the exact next command for the
user (with the real feature name) — ask which suite they want first:
- v1 story-based suite: `/eureka:init <feature>` — fill in the scaffolded context docs
  (`architecture.md` / `testing.md` / `api.md` / `tech-design/codebase_scan.md`) first.
- Spec-driven (SDD) suite: `/eureka:sdd-init <feature>` — same: fill in the scaffolded context
  docs first.
- PRD-driven, several repos (prd suite): `/eureka:prd-init <feature>` — fill in
  `context/repos/<label>/` for each repo first.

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

## Notes

- `context` is a **reserved** folder under `docs/agora/` — do not use it as a feature slug.
- `agora.project.json` sits **beside** `context/`, not inside it: `context/` holds prose that gets
  injected into prompts, this is machine-readable config that never gets injected.
- Per-**project** (run once), unlike `/eureka:init` which is per-**feature**.
