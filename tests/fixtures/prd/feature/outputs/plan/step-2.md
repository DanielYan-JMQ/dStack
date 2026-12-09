### Step 2: Preview endpoint for a candidate CSV

**Repo:** backend
**Depends on:** ST-1
**Delivers:** S-1.AC-1, S-1.AC-2, S-1.AC-3
**Implements:** API-1
**Consumes:** none
**Size:** M
**Flags:** None
**Not in this step:** `routes/api.php` is also edited by ST-3 and ST-6 (they add their own routes); `app/Http/Controllers/Api/CandidateInviteController.php` is also edited by ST-3 (adds `store`).
**Commit message:** feat(invites): add CSV preview endpoint

#### Distilled Context
- S-1.AC-1: Given a job I own, when I upload a CSV with valid rows, then I see one preview line per row.
- S-1.AC-2: Given a row with the email "bob@", when the preview shows, then that row says "Invalid email".
- S-1.AC-3: Given a file with 501 rows, when I upload it, then I see "A file can have at most 500 candidates" and no preview.
- API-1 (verbatim from EDD §5): POST /api/jobs/{job}/invites/preview · auth `auth:sanctum` + `JobPolicy@update` · multipart `file` · 200 `{"rows":[{"line":2,"name":"Ann","email":"ann@x.io","valid":true,"reason":null}]}` · 422 `TOO_MANY_ROWS`, 422 `INVALID_CSV`, 403.
- Reuse: `JobPolicy@update` (`app/Policies/JobPolicy.php:20`); FormRequest pattern as in `app/Http/Requests/StoreJobRequest.php`.

#### Tasks
- [ ] `InviteCsvParser::parse(UploadedFile $file): array` — returns rows with `line,name,email,valid,reason`; `reason = "Invalid email"` when `filter_var` fails.
- [ ] `PreviewInvitesRequest` — `file: required|file|mimes:csv,txt`; authorize via `JobPolicy@update`.
- [ ] `CandidateInviteController@preview` — 422 `TOO_MANY_ROWS` when > 500 data rows; 422 `INVALID_CSV` when a column is missing.
- [ ] Route in the `auth:sanctum` group.

#### Files to Create / Modify
| File | Action | Key details |
|------|--------|-------------|
| `app/Services/InviteCsvParser.php` | create | parse + validate rows |
| `app/Http/Requests/PreviewInvitesRequest.php` | create | file rule + policy |
| `app/Http/Controllers/Api/CandidateInviteController.php` | create | `preview` |
| `routes/api.php` | modify | preview route |
| `tests/Feature/InvitePreviewTest.php` | create | AC-1..3, 403 |

#### Tests & Verification
- `php artisan test --filter=InvitePreviewTest`
- `./vendor/bin/pint --test app/Services/InviteCsvParser.php app/Http`

#### Hand-off
`POST /api/jobs/{job}/invites/preview` exists and returns the API-1 shape. ST-4 consumes it.
