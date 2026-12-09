---
name: prd-init
description: Use to scaffold a new prd-suite Agora feature workspace under docs/agora/<feature>/ — the start of the PRD-driven, multi-repo pipeline (refine PRD → stories → EDD → step plan → implement one step at a time → verify), with Jira and Confluence publishing. Invoked as /eureka:prd-init. Triggers on "agora prd init", "start a prd feature", "scaffold a PRD feature", "new feature from a PRD across backend and frontend".
---

# prd-init — scaffold a prd-suite feature workspace

Creates `docs/agora/<feature>/` in the **primary repo** (the first entry of `repos`, usually the
backend). **Scaffold-only**: it creates the tree, the config and the input files, checks the
working set, and runs no model.

The prd suite is the third suite in this plugin, next to the classic suite (`/eureka:init`) and the
SDD suite (`/eureka:sdd-init`). A feature lives its whole life in one suite; `"suite": "prd"` in
`agora.json` marks this one, and every `prd-*` stage refuses a feature from another suite.

## Arguments

`<feature-slug>` — e.g. `proj-120-bulk-invite`. Slugify prose to lowercase kebab-case.
Optional `--epic <KEY>` — the Jira Epic the stories go under (you create the Epic by hand).

### A ticket key or URL is also a valid argument

If the argument is a Jira key (`PROJ-123`), a `…/browse/PROJ-123` URL, or an Azure DevOps work-item
link rather than a slug, **do not scaffold yet and do not fetch the ticket yourself**. Invoke the
`eureka:jira-to-agora` skill with the Skill tool and let it run first. It owns the fetch path:

- The Atlassian connector is authenticated only on the **company** profile (`~/.claude`), not on the
  personal profile most sessions run under. `jira-to-agora/scripts/fetch-jira.sh` shells out to a
  headless company-profile Claude to read the ticket. Calling the Atlassian tools from here returns
  "not authenticated".
- It derives the slug from the key and summary, classifies **bug** versus **feature**, writes the
  ticket verbatim into `inputs/prd_raw.md` (this suite's input file — `inputs/requirements.md` is
  sdd's and is never created here) under a `## Source` heading, keeps the raw fetch as
  `inputs/jira-<KEY>.md`, and adds a bug-framing block for defects.
- It also checks whether the ticket has already been built — a merged PR naming the key, or a
  status of In Review / Done — and says so before anything else.

`jira-to-agora` calls back into THIS skill to do the scaffolding, so the flow below still runs
exactly once. Do not duplicate its steps here.

**For an Azure DevOps work item** there is no fetch script. Ask the user to paste the title and
description, then treat it as prose and continue with the flow below. Record the work-item URL under
`## Source` in `inputs/prd_raw.md` so the trail survives.

### A design link (claude.ai artifact) in the input

If the ticket or the pasted input links a claude.ai artifact (`claude.ai/artifact/…` or
`claude.ai/code/artifact/…`, often wireframes), export it to disk **before the first stage**, so
every author, reviewer and child model reads the same files:

```bash
export-artifact "<url>" docs/agora/<feature>/inputs/design/artifact
```

Invoke the `artifact-export` skill for the details. Only the company account can open these links:
the personal profile, headless `claude -p` children and codex cannot, so the link alone is not an
input. Record the URL, the export date and the screen list in `inputs/design/README.md`. Re-run the
export if the designer changes the artifact. If the export fails, say so and continue: the stages
then raise the design-dependent items as Open Questions.

## Flow

1. **Resolve the repo root** (git top-level of the current directory). Target =
   `docs/agora/<feature-slug>/`. If it exists and is non-empty, **stop and ask** (never clobber).
   `context` is reserved — refuse it as a slug.
2. **Git policy** — see the section below (check, ask before editing `.gitignore`, untrack caveat).
3. **Create the tree** (no `.gitkeep` files — the workspace is git-ignored):
   ```
   docs/agora/<feature>/
     inputs/
     outputs/stories/  outputs/plan/  outputs/scouts/  outputs/story_checks/  outputs/artifacts/publish/
     history/
   ```
4. **Render the templates** from this skill's `templates/`, replacing `{{FEATURE}}`:
   `README.md`, `agora.json`, `inputs/{prd_raw,refine,stories,edd,plan,implement,verify}.md`, and
   `outputs/questions.md` (the empty question ledger that prd-refine's `qledger` calls read).
5. **Resolve and check the working set.** Run
   `resolve-config --feature-dir docs/agora/<feature> --explain --dispatch`.
   - If `repos` is empty, **ask** the user for every repo: a label (`backend`, `frontend`, `admin-api`
     …), a path, and the base branch. The first one must be the current repo (it holds the
     workspace). Ask whether this list is project-wide (write it to `docs/agora/agora.project.json`;
     create that file from `/eureka:setup`'s template if it is missing) or only for this feature
     (write it to the feature's `agora.json`). Project-wide is the normal answer.
   - For every repo: `git -C <path> rev-parse --show-toplevel` must succeed. A path that is not a
     git repo stops the scaffold.
   - Tell the user that this Claude Code session must be able to read and edit every non-primary
     repo: start Claude with `--add-dir <path>` for each, or run `/add-dir <path>` now. Scouts and
     implementers will fail on a repo the session cannot reach.
6. **Publishing targets (optional now, required before `/eureka:prd-publish`).** Ask for the Jira
   Epic key (feature level: `"jira": {"epic_key": "..."}` in `agora.json`) and — if the project file
   does not already have them — the Jira project key and the Confluence space key and parent page id
   (project level). Skipping is fine; `publish-sync` names whatever is missing when it is needed.
7. **Branch freshness gate** — below, once per repo.
8. **Refresh the preset table** in the new `README.md`: replace the block between
   `<!-- AGORA_PRESETS_TABLE ... -->` and `<!-- /AGORA_PRESETS_TABLE -->` with the output of
   `run-model.sh --list`.
9. **Show the resolved config** again (`resolve-config … --explain --dispatch`), so the user sees
   which model plays each role in each stage and where each value came from.

### Branch freshness gate

Resolve the base ref: `resolve-config --feature-dir docs/agora/<feature>` → the `base_ref` of each
entry in `repos` (already filled from `git_base_ref` when empty). Then, per repo in the working set:

1. Best-effort `git fetch <remote> <base>` — skip silently if offline. If the base ref already names
   a remote-tracking ref (`origin/<branch>`, e.g. `origin/UAT`), use it as-is and fetch its
   underlying branch instead (`git fetch origin UAT`) — `git fetch <remote> origin/<branch>` is an
   invalid refspec and would silently leave `origin/<branch>` stale.
2. `git rev-list --left-right --count origin/<base>...HEAD` (if `<base>` is already
   `origin/`-prefixed, use it directly rather than doubling the prefix; otherwise fall back to
   `<base>...HEAD` when there is no `origin/<base>`; if neither resolves, say so and stop — do not
   guess a base).
3. Report the ahead/behind counts per repo to the user every run.
4. **If any repo is behind ≥ 30 commits: stop and ask** — rebase/merge first (recommended) or
   proceed on the stale tree; record the choice and the counts in `inputs/refine.md`. A PRD refined
   against a stale tree is rework waiting to happen (PROJ-57: 289 behind; the mid-design rebase
   invalidated an approved requirements artifact).

### Next step

When the workspace is scaffolded, the working set checks out, and the freshness gate is done, tell
the user the exact next command (with the real feature name):
`/eureka:prd-refine <feature>` — paste the PM's PRD (or your own words) into
`inputs/prd_raw.md` first.

## Git policy — `docs/agora/` is git-ignored

The agora workspace is **local working memory**, not tracked content. Before scaffolding:

1. Check whether it is already ignored: `git check-ignore -q docs/agora`.
2. If it is **not**, show the user the line and **ask before editing**, then append to the repo's
   `.gitignore`:
   ```
   # Agora workspace (local working memory)
   docs/agora/
   ```
3. If anything under it is **already tracked** (`git ls-files docs/agora`), say so plainly: adding a
   `.gitignore` entry does **not** untrack existing files — that needs
   `git rm -r --cached docs/agora`, which the user should run themselves.

Only the primary repo holds a workspace. The other repos get code changes and commits, never agora
files. `history/` is a permanent record locally only. No `.gitkeep` files are created anywhere:
they would be ignored too and would preserve nothing.

## Conventions this scaffold encodes

- **Config is a 3-level cascade** — task (`docs/agora/<feature>/agora.json`) → project
  (`docs/agora/agora.project.json`) → the plugin's built-in defaults. A key that is `""` / `[]` /
  `{}` / `null` / absent **inherits**. Never read `agora.json` directly to decide a model or a repo —
  always use `resolve-config`, the single source of truth for defaults (`resolve-config --defaults`).
- `feature`, `stage` and `suite` are task-only and never inherited.
- The prd-only keys (`commit_mode`, `feature_branch`, `jira`, `confluence`, `stages`) exist only for
  `"suite": "prd"`; the SDD and classic suites never see them.
- Deliverables go to `outputs/`; every round goes to its own write-once `history/<stage>/round-NN/`.
