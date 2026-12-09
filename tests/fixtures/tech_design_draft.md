# Tech Design — Team Notes CSV Export

## Codebase Findings

1. **Main entities** — `notes` table (`id`, `team_id`, `body`, `created_at`), per
   `database/migrations/2024_01_01_000000_create_notes_table.php`. No new tables required.
2. **Existing services & controllers** — `App\Http\Controllers\NoteController@index`
   (registered in `routes/api.php`) already lists notes for the current user's team.
3. **Role & permission checks** — `App\Models\User::isTeamLead(int $teamId): bool`.
4. **Existing tenant-scoping logic** — `App\Models\Note::scopeForTeam($query, int $teamId)`;
   every existing read path goes through it.

## Goals & Non-Goals

**Goal:** a team lead can download a CSV of their own team's notes.
**Non-goals:** PDF export, scheduled exports.

## Background

Leads currently screenshot the notes list. See `requirements_final.md` Phase 1.

## Proposed Design

Add `GET /api/teams/{team}/notes/export` handled by a new
`App\Http\Controllers\NoteExportController@export`, which streams a CSV built from
`Note::forTeam($teamId)`.

## Alternatives Considered

A queued job writing to object storage — rejected as overkill for the expected volume.

## Risks & Mitigations

Large teams could produce a large response body; mitigate later with pagination if needed.

## Success Metrics

Exports per week; zero cross-team leakage incidents.

## Open Questions

None.

## Implementation Plans

### Plan 1: CSV export endpoint for team notes

**Scope:** Story 1.1 — Export my team's notes to CSV. Ship the export endpoint.

**Not in this plan:** PDF export, scheduled exports.

#### Distilled Context
- AC1: a team lead receives a CSV containing only notes belonging to their team.
- `notes` columns read: `id`, `team_id`, `body`, `created_at`.

#### Tasks
- [ ] Add the export endpoint.
- [ ] Wire up the route.

#### Files to Create / Modify
| File | Action | Key details |
|------|--------|-------------|
| `app/Http/Controllers/NoteExportController.php` | create | `export()` |
| `routes/api.php` | modify | register the export route |

#### Validation Rules (for request classes)
None — this plan has no request validation.

#### API Endpoints
| Method | Route | Controller method | Auth | Notes |
|--------|-------|-------------------|------|-------|
| GET | `/api/teams/{team}/notes/export` | `export` | ? | returns `text/csv` |

#### Hand-off to Next Plan
None — this is the only plan.
