# EDD — Bulk invite candidates

## 1. Overview
Implements PRD-1..PRD-3 (PRD-4 withdrawn). The backend adds an invites table, three endpoints and a
queued email. The frontend adds a bulk-invite page on the job and a public invite landing page.

## 2. Codebase findings
### backend
- Jobs: `backend:app/Models/Job.php:12` — `Job` belongs to a `Team`; policy `backend:app/Policies/JobPolicy.php:20` (`update`).
- API routes: `backend:routes/api.php:1` — `auth:sanctum` group.
- Mail is queued through `backend:app/Mail/` classes; queue = redis (`backend:config/queue.php:15`).
### frontend
- Job pages: `frontend:src/pages/jobs/JobDetailPage.tsx:1`.
- API client: `frontend:src/api/client.ts:5` (axios instance with the token).
- Public routes: `frontend:src/routes.tsx:40` (`<PublicLayout>`).

## 3. Architecture
Backend owns data and rules. Frontend renders and calls the API. The contract below is the only
interface between the two repos.

## 4. Data model
#### DM-1: `candidate_invites` table
**Owner:** backend · **Consumers:** none
Columns: `id`, `job_id` (FK jobs), `name`, `email`, `token` (64, unique), `invited_by` (FK users),
`expires_at`, timestamps. Unique index (`job_id`, `email`).

## 5. Cross-repo contract

#### API-1: POST /api/jobs/{job}/invites/preview
**Owner:** backend · **Consumers:** frontend
Auth: `auth:sanctum` + `JobPolicy@update`. Request: multipart `file` (CSV, `name,email`).
Response 200: `{"rows":[{"line":2,"name":"Ann","email":"ann@x.io","valid":true,"reason":null}]}`.
Errors: 422 `TOO_MANY_ROWS` (> 500 rows), 422 `INVALID_CSV` (missing columns), 403 not the job's team.

#### API-2: POST /api/jobs/{job}/invites
**Owner:** backend · **Consumers:** frontend
Auth: as API-1. Request: `{"rows":[{"name":"Ann","email":"ann@x.io"}]}` (max 500).
Response 201: `{"sent":8,"duplicates":2}`. Errors: 422 `TOO_MANY_ROWS`, 403.

#### API-3: GET /api/invites/{token}
**Owner:** backend · **Consumers:** frontend
Public. Response 200: `{"job_id":7,"name":"Ann","email":"ann@x.io"}`. Errors: 410 `INVITE_EXPIRED`, 404.

#### EV-1: `InviteCreated` event → queued `CandidateInviteMail`
**Owner:** backend · **Consumers:** none

## 6. Backend design
`CandidateInviteController@preview` / `@store`, `InviteTokenController@show`, `InviteCsvParser`
service, FormRequests per endpoint.

## 7. Frontend design
`BulkInvitePage` (upload → preview table → send → result), `InviteLandingPage` (public). Server state
with React Query. UX states: loading, empty file, error from API error keys.

## 8. Story mapping
- S-1 → API-1, `BulkInvitePage` preview. S-2 → API-2, DM-1, EV-1. S-3 → API-3.

## 9. Failure modes
- FM-1 (S-2.AC-2): two sends at once → the unique index turns the second insert into a duplicate.
- FM-2 (S-3.AC-2): clock skew → `expires_at` is compared in UTC on the server only.

## 10. Blast radius
- backend: `routes/api.php` (new routes only). frontend: `src/routes.tsx` (new public route).

## 11. Rollout
Backend first (migration + endpoints), then frontend. No feature flag.

## 12. Open questions
None.
