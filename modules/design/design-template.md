# Design and unit template

Use this format for `outputs/design.md` and `outputs/units/unit-NN.md`. Omit function bodies, but never omit an unguessable contract detail. Specify exact files, complete signatures, defaults, wire/header formats, error modes, locking rules, and concrete test cases.

## `outputs/design.md` sections

```markdown
# Design: <Feature name>

## Goal
- **Goal:** <1–2 sentences covering upstream requirement IDs>
- **Non-goals:** <what this design deliberately leaves out>
- **Anti-goals:** <what would make this fail even if tests pass>

## Current state
- Cite real files opened (`path/file.ext:line`) and how the relevant path works today.

## Approach
- **Chosen approach:** <concise architecture and why>
- **Alternatives (optional):** omit when requirements pin the shape; otherwise 1–2 lines on why obvious alternatives do not fit, or a compact tradeoff table when a real fork existed.
- **Blast radius:** <beyond grep: wire JSON, DB columns, async/teardown order, flags; state the one safety invariant everything rests on and whether a probe proved it or marked it unproven>

## Interfaces
- Core data shapes, types, seams, and error modes. Prefer deep modules: inject dependencies and return values so tests cross the same interface as callers.
- Model stateful logic as a state machine or typed union instead of synced booleans. Sequence dead-code removal before new shapes, and omit speculative guards beyond the spec.

## Review focus
- List 3–5 concrete edge cases or failure modes implied by the requirement, naming which `unit-NN` tests each one.

## Execution waves
- Filled automatically by `bin/design-tool check --write-waves`.
```

## `outputs/units/unit-NN.md` contract

Split into vertical slices (each delivers an independently testable capability). Extract independent caller hooks, middleware seams, and pure modules into Wave 1 whenever they do not depend on new storage or business logic. Use expand–contract for wide refactors, and keep earlier unit tests green through the contract unit. Put shared types or migrations in `unit-01`. Optional `unit-00.md` holds manual infrastructure prerequisites only.

```markdown
# Unit 02 — Pure CSV export formatter (FR-1)

- **Depends on:** unit-01
- **Files:**
  - Create: `src/export/csvFormatter.ts`
  - Modify: `src/export/index.ts`
  - Test: `tests/export/csvFormatter.test.ts`
- **Not in this unit:** `src/export/auditWriter.ts` (unit-03)
- **Shared state:** none
- **Interfaces:**
  - Consumes: `ExportFilter` from `unit-01` (`src/export/types.ts`)
  - Produces: `formatCsv(rows: ExportRow[], filter: ExportFilter): string`
- **Behavior and edge cases:**
  - Escapes commas, quotes, and leading formula chars (`=`, `+`, `-`, `@`).
  - Returns header-only CSV on empty `rows`; raises `ValueError` on `null` rows.
- **Tests:**
  - Positive: multi-row export with quoted fields matches expected RFC 4180 output.
  - Boundary and error: empty rows return header only; formula prefixes are neutralized; invalid input raises `ValueError`.
- **Verify:** `npm test -- tests/export/csvFormatter.test.ts`
```

### Unguessable contract checklist
- **Signatures, units, and boundaries:** spell out every method, import path, default, wire/CLI format (including literal casing like `true`/`false`), unit (`ms`/`s`, `bytes`), clock, and boundary (`>` vs. `>=`). Never leave `...` placeholders.
- **Bounds, errors, and compatibility:** specify `null`, empty, negative, and oversized inputs, fail-open vs. fail-closed behavior, config/env precedence, and preserve existing signatures and defaults.
- **Concurrency, idempotency, and lifecycle:** state thread/process lock and retry order, additive or expand–contract migration rules, and explicit cleanup helpers (`close`, teardown).
- **Deterministic tests:** list concrete positive, boundary, error, and concurrency assertions per unit. Never write weak bounds like "at most N" that pass when every call fails.

### Field rules (enforced by `bin/design-tool check`)
- **`Depends on`:** `none` or `unit-NN` IDs (including `unit-00` when present). No cycles.
- **`Files`:** every `Modify:` path must exist in the repo or be created by an ancestor unit. Every `path:line` citation must exist within line bounds (bare paths without `:line` are allowed in prose). Independent units must not touch the same canonical file.
- **`Not in this unit`:** name sibling files or shared-file responsibilities excluded from this unit so implementers do not pull later work forward.
- **`Shared state`:** `none` | `db` | `port` | `fixture` | `container` (optional parenthetical note allowed, e.g., `none (isolated temp SQLite)`). Separate before serializing: prefer isolated temp DBs, dirs, or keys per unit so waves run in parallel. Reserve `db`/`port`/`fixture`/`container` for a real shared-writer invariant. Two units run in parallel `[P]` only when dependency-free, file-disjoint, and `Shared state: none`.
- **`Interfaces`:** must declare both `Consumes:` and `Produces:` so isolated workers match types without reading sibling branches. Repeat repo-wide runtime constraints (such as `from __future__ import annotations`) in every unit creating new code.
- **`Behavior and edge cases` and `Tests`:** include non-empty bullets in both sections (missing or empty blocks emit warnings). For migrations, state whether existing behavior (bugs included) must match.
- **`Verify`:** concrete unit or integration test command (never `TBD` or `run tests`). For user-facing or perf-sensitive slices, add a live check or perf probe with a measured baseline.
- **Requirements and prerequisites:** cover every upstream `FR-N`/`REQ-N`/`PRD-N` ID across `outputs/design.md` or `outputs/units/`. Optional `unit-00.md` is a plain checklist (no `Files:` or `Interfaces:` needed, excluded from `Execution waves`) that exports to `outputs/tasks/task-0.md`.
