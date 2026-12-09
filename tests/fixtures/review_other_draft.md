## Verify Review

### P0 — Critical
- `app/Http/Controllers/NoteExportController.php:10` — `public function export(Request $request, $teamId)` — there is no team-lead authorization check, so any caller can export another team's notes, violating AC2 — call `User::isTeamLead((int) $teamId)` and return HTTP 403 with `"You are not a lead of this team."`.

### P1 — Important
- `app/Models/Note.php:88` — `scopeForTeam()` performs an unindexed lookup on `notes.team_id`, which will table-scan for large teams — add a composite index.

### P2 — Minor
- `app/Http/Controllers/NoteExportController.php:9` — CSV assembly lives in the controller; it belongs in a dedicated export service per the project's thin-controller rule — extract a `NoteExportService`.

VERDICT: NEEDS REVISION
BLOCKERS: 2
