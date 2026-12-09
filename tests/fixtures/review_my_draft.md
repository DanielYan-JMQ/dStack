## Verify Review

### P0 — Critical
- `routes/api.php:17` — `Route::get('/teams/{team}/notes/export', [NoteExportController::class, 'export']);` — the export route is registered outside the `auth:api` middleware group, so team notes are exposed unauthenticated — move it inside the authenticated group.
- `app/Http/Controllers/NoteExportController.php:12` — `DB::select("SELECT * FROM notes WHERE team_id = " . $teamId)` — route input is concatenated into raw SQL, enabling SQL injection, and it violates the no-raw-SQL standard — use `Note::forTeam((int) $teamId)`.

### P1 — Important
- `tests/Feature/NoteExportTest.php` — the plan explicitly requires a feature test covering AC1 and AC2; no test file was added — add it.
- `app/Http/Controllers/NoteExportController.php:45` — an unused `Illuminate\Support\Facades\Log` import is left at the top of the class — remove it.

### P2 — Minor
- None found.

VERDICT: NEEDS REVISION
BLOCKERS: 4
