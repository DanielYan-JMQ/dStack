# Requirement Brief and Decisions Template

Use this format for `outputs/requirement.md` and `outputs/questions.md`. Write plain human prose with direct inline `path:line` citations. Omit internal pipeline bookkeeping (`L2`, `surface:`, `CF-N`, `Route: Not set yet`).

## 1. `outputs/requirement.md`

```markdown
# Requirement Brief: <short title>

Status: draft | ready

## Goal
<1–3 plain sentences stating the real user value and core constraints from the request.>

## Current behavior
- `<path:line>`: <verified fact about existing code, callers, signatures, storage, or error handling>
- Baseline tests: `<exact native repo test command>` -> <measured count and pass status> (use the repo's real test runner without installing external tools, e.g. `python3 -m unittest discover -s tests`, `pytest`, `go test`, `npm test`)

## Risks and edge cases
- **R-1 (<short name>):** <concise failure mechanism and `path:line` without repeating Current behavior verbatim; name which `REQ-N` or `Q-N` addresses it>

## Scope
- **In (ADDED / MODIFIED / REMOVED):** <observable behavior deltas with concrete proposed contracts: field names, types, defaults, placement order, flag or subcommand spellings, and exact output row/JSON shapes; every `*(assumes Q-N = a)*` must match `Q-N`'s `(Recommended)` option>
- **Out / Deferred:** <nearest thing a reader might expect that stays out of scope>
- **Affected files:** `<path>` (<why it changes>)

## Done when
1. **REQ-1:** <concrete numerical or observable checkable condition grounded in real entry points> *(assumes Q-N = a, if draft)* — check: `<targeted native test module/file for this REQ; use full suite only on the final regression REQ>`

## Constraints
- <real constraints from the request or verified repo code; never invent runtime floors, and verify no recommendation in `outputs/questions.md` contradicts an explicit constraint>

## Open decisions
- Summary of open blocking choices in sibling `questions.md` (or settled choices recorded as `Q-N: chose X over Y; <reason>`). Keep internal workflow names out of brief prose.
```

## 2. Silent Risk Scan (Internal Only)
Before finalizing `## Risks and edge cases`, inspect the real code for:
1. Money, math, rounding, and boundary caps (e.g., discount vs. refund cap, zero/negative values; prefer loud rejection over silent clamping for out-of-range money inputs).
2. Persistence safety (atomic `.tmp` + rename, temp-file cleanup, legacy load defaults, and exact downgrade behavior: trace whether old code drops new keys on re-save vs. raises `TypeError` on `**kwargs` splatting).
3. Concurrency and overwrites (races, deterministic filename or slug collisions, existing-file overwrite defaults).
4. Caller compatibility (function AND dataclass/class positional argument order, CLI flags, exit codes, serialized JSON/CSV stdout contracts, uncaught exceptions outside `try`).
5. Input edge cases (empty strings, directories vs. files, malformed persisted files, vague adjectives).
6. Entry points and lifecycle (how inputs enter: existing CLI, new CLI, or library API; whether they may change after downstream state exists). Never assume an unlisted CLI surface without asking in `questions.md`.

## 3. `outputs/questions.md` (Plain Product Decisions Only)
- Start with one fast-path line: `Reply "Accept all" to confirm every recommendation, or "Change Q-N" to adjust specific items.`
- Include **only genuine product/behavior decisions** (typically 3–7, ranked by impact × uncertainty).
- **Never ask:** code facts (look them up), empirical/runtime quirks (tag for `design-run` probes), or settled defaults that break an explicit constraint.
- **Never self-decide** high-cost scope additions (cross-process locking, schema migrations, breaking defaults).
- **Never recommend a no-op stub** that strips the core capability requested (e.g., a $0 promo code).
- Format each question in plain product language (zero `CF-N` IDs or internal variable names):

```markdown
### Q-1: <Plain-English product question?>
- **(a) <Option A> (Recommended):** <clear user-visible effect>
- **(b) <Option B>:** <clear user-visible effect>
- **If wrong:** <concrete user or caller consequence>
```
