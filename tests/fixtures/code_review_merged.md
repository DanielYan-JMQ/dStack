# Consolidated Code Review

## P0 — Critical
- `routes/api.php:17` — the export route is registered outside the `auth:api` middleware group, exposing team notes unauthenticated — move it inside the authenticated group.
- `app/Http/Controllers/NoteExportController.php:12` — route input concatenated into raw SQL enables SQL injection and violates the no-raw-SQL standard — use `Note::forTeam((int) $teamId)`.
- `app/Http/Controllers/NoteExportController.php:10` — no team-lead authorization check, so any caller can export another team's notes (AC2) — call `User::isTeamLead((int) $teamId)` and return 403.

## P1 — Important
- `app/Http/Controllers/NoteExportController.php:14` — CSV values are concatenated without quoting or escaping, so bodies containing commas or newlines produce malformed records — use `fputcsv`.

## P2 — Minor
- `app/Http/Controllers/NoteExportController.php:9` — CSV assembly lives in the controller; extract a `NoteExportService` per the thin-controller rule.

## Summary
The change is small but carries three critical defects around authentication, authorization and SQL
construction. Main risk areas: tenant isolation and injection.
