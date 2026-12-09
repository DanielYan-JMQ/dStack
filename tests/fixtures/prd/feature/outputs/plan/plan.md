# Plan — bulk-invite

## Steps
| Step | Repo | Title | Depends on | Delivers |
|---|---|---|---|---|
| ST-1 | backend | Candidate invites table and model | — | S-2.AC-2 |
| ST-2 | backend | Preview endpoint for a candidate CSV | ST-1 | S-1.AC-1..3 |
| ST-3 | backend | Send endpoint, event and queued email | ST-1 | S-2.AC-1..3 |
| ST-4 | frontend | Upload and preview UI | ST-2 | S-1.AC-1..3 |
| ST-5 | frontend | Send button and result message | ST-3, ST-4 | S-2.AC-1..2 |
| ST-6 | backend | Invite token endpoint | ST-1 | S-3.AC-1..2 |
| ST-7 | frontend | Public invite landing page | ST-6 (contract-only) | S-3.AC-1..2 |

## Waves
Computed by `plan-graph --strict`: wave 1 = ST-1, ST-7 · wave 2 = ST-2, ST-3, ST-6 · wave 3 = ST-4 · wave 4 = ST-5.

## Not delivered by code
None.
