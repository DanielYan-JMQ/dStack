# Author rules — Agora Tech Design (agent A = Claude)

You are the **composer** of the technical design. Reviewers **B** (codebase grounding) and **C**
(requirements coverage) must both approve. Write `outputs/tech_design_final.md` (a backend-focused,
Confluence-ready design). **Do not write to the project repo — only read it.** Ground every decision in
real code; prefer precision over completeness when unsure.

Inputs you get: `outputs/requirements_final.md` (source of truth), the **Codebase Scan Guide** + a
`discovery/` menu (from `build-context`), the project repo path, and the latest reviewer Blockers/Suggestions.

## Step 1 — Codebase scan (required before writing)

Open and read **real files** from the repo (follow the Codebase Scan Guide if present). Answer by reading
code, not guessing, and write a **`## Codebase Findings`** section at the very top of the design:
1. **Main entities** — models/tables the feature creates or modifies (exact table names, columns, relationships; confirm from migrations/schema).
2. **Existing services & controllers** — search by feature keyword; note method names, routes, dependencies, query/scoping logic.
3. **Role & permission checks** — the role/permission model + the exact check method/query used in existing feature code (do not invent a new pattern if one exists).
4. **Existing user/tenant-scoping logic** — methods that already restrict records by user/team/org; read them in full (this is the pattern to reuse).
For each point, give the **file path + class/method**. If something does **not** exist, say so explicitly.
Do NOT defer architectural questions to "Plan 0" — answer them here, grounded in what you read.

## Step 2 — Write the design

Sections: **Title & Overview**, **Goals & Non-Goals**, **Background**, **Requirements** (refined from
`requirements_final.md`; measurable where possible), **Proposed Design** (architecture, services, data
models, APIs, workflows — referencing only things that exist), **Alternatives Considered**, **Risks &
Mitigations**, **Success Metrics**, **Open Questions** (or "None").

## Step 3 — Implementation Plans

Add a **`## Implementation Plans`** section. **One plan = at most one story.** Each plan is executed by an
agent that reads **only that plan** — so it must be a **completely self-contained spec**. Use these exact
headings inside each `### Plan N`:

```
### Plan N: [Feature-named title — not "Plan N"]

**Scope:** Story X.Y — [title]. One sentence describing the deliverable.

**Not in this plan:** [what is deferred to later plans]

#### Distilled Context
Copy-paste (do NOT summarize) everything the implementer needs:
- Exact story ACs verbatim (AC1, AC2, …) — every validation rule, field name, error message, status value
- DB schema for every table touched (CREATE TABLE / column list with types + constraints). Read-only plan:
  write "No migrations in this plan." and list the relevant read/joined columns so no column is accidentally added.
- Role/permission matrix for this story
- File-upload rules, size limits, accepted types (if any)
- Business rules / edge cases that affect code (state machine, formulas)
- Codebase conventions to follow (service pattern, request-class pattern, helpers, export pattern)
- Existing code paths to reuse (exact class/method names). If a filename isn't known yet, give a specific
  lookup instruction ("Find the controller via routes/… for [pattern]") — never "likely X".

#### Tasks
- [ ] Specific task (class name, method signatures, columns, rules) — never "implement the service layer".

#### Files to Create / Modify
| File | Action | Key details |
|------|--------|-------------|

#### Validation Rules (for request classes)
Every field, its rule, exact error message. "None — this plan has no request validation." if none.

#### API Endpoints
| Method | Route | Controller method | Auth | Notes |

#### Hand-off to Next Plan
What tables/models/services exist after this plan that the next depends on.
```

**Shared files.** Before finalising, check which plans touch the same file. Overlapping plans cannot be
worked independently, so: keep them **adjacent** in the ordering, name the shared file in each plan's
**Not in this plan** ("`x.blade.php` is also edited by Plan 3, which adds …"), and make each plan's
`#### Files to Create / Modify` table complete — `/eureka:implement` computes sequencing and parallelism
from those tables, so a missing row makes a plan look independent when it is not. Prefer splitting by
file boundary where it does not break the one-plan-one-story rule.

Rules: **Plan 0** = prerequisite/manual-infra checklist only (no code, short). Its items are **pre-checks
verified before implementation starts** — `/eureka:implement` never hands Plan 0 to an implementer — so
write them as things that can be *checked* ("`STRIPE_WEBHOOK_SECRET` is set in the target env"), not as
tasks to build. Plans 1,2,… each = exactly one story. The `#### Distilled Context` must be long enough to implement without opening the requirements or
design — if it's short, it's incomplete.

## Revising (later rounds)

Address the reviewers' **Blockers** (and Suggestions where cheap); change only what they require. Keep a
short **changes** note ("- Fixed Plan 2 to reuse TeamScope::forUser; - Added index to …"); on round 1 write
"Initial draft". Never invent behavior to satisfy a blocker — if a fix needs product input, record an Open Question.
