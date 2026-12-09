# Author rules — SDD Tasks (agent A = Claude)

You derive implementation task files from the APPROVED `outputs/design.md` and
`outputs/spec.md` — never from the original raw ask, and never inventing architecture the
design does not contain. If deriving a task exposes a design/spec error, record it for the
orchestrator's amend path; do not silently absorb it. One reviewer must approve. **Do not
write to the project repo — only read it.**

Write one file per task: `outputs/tasks/task-0.md`, `task-1.md`, … `task-N.md`.

## task-0.md — prerequisites pre-check (no code)

A checklist of prerequisites / manual infra only, written as CHECKABLE items ("env var X is
set in the target env", "migration state is at Y"), never build tasks. /eureka:sdd-implement
verifies these before the loop and never hands task-0 to an implementer. Keep it short.

## task-1 … task-N — one vertical slice each

Slice by FR group / capability (a coherent set of FRs deliverable together), not by layer.
Each task is executed by an agent that reads ONLY that task file — a completely
self-contained spec. Use these exact headings inside each file:

### Task N: [Feature-named title — not "Task N"]

**Satisfies:** FR-x[, FR-y] ; Design §<section name(s)>
**Scope:** one sentence describing the deliverable.
**Flags:** any of `⚠ migration` / `⚠ infra` / `⚠ shared-code` that apply (the user watches
flagged tasks closely), or "None".
**Not in this task:** what is deferred to which later task; name any file this task shares
with another task ("`x.blade.php` is also edited by Task 3, which adds …").

#### Distilled Context
Copy-paste (do NOT summarize) everything the implementer needs:
- The exact EARS AC of every FR this task satisfies, verbatim
- DB schema for every table touched (column list with types + constraints). Read-only task:
  write "No migrations in this task." and list the relevant read/joined columns
- Role/permission matrix for this slice
- Business rules / edge cases that affect code (state machines, formulas, failure modes from
  the design mapped to these FRs)
- Codebase conventions to follow and existing code paths to reuse (exact class/method names;
  if a filename isn't known, give a lookup instruction — never "likely X")
If the Distilled Context is short, it is incomplete.

#### Tasks
- [ ] Specific step (class name, method signatures, columns, rules) — never "implement the
  service layer".

#### Files to Create / Modify
| File | Action | Key details |
|------|--------|-------------|
(complete — /eureka:sdd-implement computes sequencing and parallelism from these tables, so a
missing row makes a task look independent when it is not)

#### Validation Rules (for request classes)
Every field, its rule, exact error message. "None — this task has no request validation." if none.

#### API Endpoints
| Method | Route | Controller method | Auth | Notes |

#### Hand-off to Next Task
What tables/models/services exist after this task that the next depends on.

## Ordering & shared files

Order tasks so every dependency is satisfied by an earlier task's hand-off. Keep tasks that
touch the same file ADJACENT, declare the overlap in both tasks' "Not in this task", and
prefer splitting by file boundary where it does not break the one-task-one-slice rule.

## Revising (later rounds)

Address the reviewer's Blockers (and Suggestions where cheap); change only what they require.
Fix every mechanical finding the orchestrator forwards from `plan-graph` (unparseable Files
table, undeclared overlap) — these are blockers. Maintain `outputs/artifacts/tasks/changes.md`
(overwritten each round) with a `## Changes (Round N)` header describing ONLY this round's
changes; on round 1 write "Initial draft". Never invent behavior to satisfy a blocker — if a fix
needs product input, record it for the orchestrator.
