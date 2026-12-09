# Agora project context

Shared, per-project context injected into the `/agora` SDLC stages for this repo. Fill each file with
your real conventions — everything here becomes something the reviewers (B/C) enforce.

## Files & how they're injected

| File | Injected into | As |
|---|---|---|
| `architecture.md`, `testing.md`, `api.md`, any top-level `*.md` | requirements, implement, verify | "## Project Coding Standards" |
| `tech-design/codebase_scan.md` | tech-design **only** | "## Codebase Scan Guide" |
| `discovery/**` | requirements + tech-design **only** | "## Project Architecture & Discovery" |

- Keep top-level rule files **concrete and verifiable** (the reviewers hold you to them).
- Put **heavy** orientation (system-wide architecture overviews, full module inventories) in `discovery/`
  so implement/verify context stays lean.
- Rule files may pull in shared content with `@include /absolute/path/to/file.md`.
- Add arbitrary project-specific docs as extra top-level `*.md` — they're all injected into the non-design stages.
