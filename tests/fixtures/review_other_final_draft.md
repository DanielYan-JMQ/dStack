## Verify Review

### Changes from my independent review
- Accepted from other reviewer: unauthenticated export route — P0.
- Accepted from other reviewer: raw SQL string concatenation — P0.
- Withdrew my own: unindexed `scopeForTeam()` — `app/Models/Note.php` is not part of this change.
- Withdrew my own: extract a `NoteExportService` — ratified in `inputs/verify.md` as an intentional deviation.
- Downgraded my own: None.
- Disputed: None.

### P0 — Critical
- `app/Http/Controllers/NoteExportController.php:10` — no team-lead authorization check, so any caller can export another team's notes, violating AC2 — call `User::isTeamLead((int) $teamId)` and return HTTP 403 with `"You are not a lead of this team."`.
- `routes/api.php:17` — the export route sits outside the `auth:api` group — move it inside.
- `app/Http/Controllers/NoteExportController.php:12` — raw SQL built by string concatenation — use the Eloquent scope.

### P1 — Important
- None found.

### P2 — Minor
- None found.

VERDICT: NEEDS REVISION
BLOCKERS: 3
