# Plan 1: CSV export endpoint for team notes

**Scope:** Story 1.1 — Export my team's notes to CSV. Ship the export endpoint.

**Not in this plan:** PDF export, scheduled exports.

#### Distilled Context
- AC1: Given I am a team lead, when I request an export for my team, then I receive a CSV
  containing only notes that belong to my team.
- AC2: Given I am not a team lead, when I request an export, then the request is denied with a
  permission error (HTTP 403, message `"You are not a lead of this team."`).
- `notes` columns read: `id`, `team_id`, `body`, `created_at`.
- Reuse `App\Models\Note::scopeForTeam($query, int $teamId)` for scoping and
  `App\Models\User::isTeamLead(int $teamId): bool` for the permission check.
- Conventions: query building goes through Eloquent scopes (never raw SQL); every API route is
  registered behind the `auth:api` middleware.

#### Tasks
- [ ] Create `App\Http\Controllers\NoteExportController@export` returning `text/csv`.
- [ ] Scope the query with `Note::forTeam($teamId)`.
- [ ] Deny non-leads with 403 and the exact message above.
- [ ] Register `GET /api/teams/{team}/notes/export` behind `auth:api`.
- [ ] Add a feature test covering AC1 and AC2.

#### Files to Create / Modify
| File | Action | Key details |
|------|--------|-------------|
| `app/Http/Controllers/NoteExportController.php` | create | `export()` |
| `routes/api.php` | modify | register the export route behind `auth:api` |
| `tests/Feature/NoteExportTest.php` | create | AC1 + AC2 |

#### Validation Rules (for request classes)
None — this plan has no request validation.

#### API Endpoints
| Method | Route | Controller method | Auth | Notes |
|--------|-------|-------------------|------|-------|
| GET | `/api/teams/{team}/notes/export` | `export` | `auth:api` + team lead | returns `text/csv` |

#### Hand-off to Next Plan
None — this is the only plan.
