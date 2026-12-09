# PRD — Bulk invite candidates

## 1. Problem & goal
Recruiters invite candidates to apply one by one, by email. A recruiter with 200 sourced candidates
spends a day on it. Done means a recruiter uploads one CSV and all valid candidates get an invite.

## 2. Users & roles
- **Recruiter** — owns the job; can bulk-invite.
- **Candidate** — receives the invite; not logged in.

## 3. User flows
1. Recruiter opens a job → "Bulk invite" → uploads CSV → sees a preview → sends.
2. Candidate opens the invite link → lands on the apply page with name and email filled in.

## 4. Assumptions
- The CSV has the columns `name,email` (Q-2, answered).

## 5. Requirements

### PRD-1: Recruiter previews a candidate CSV before sending
**Priority:** Must
**Source:** inputs/prd_raw.md §2 ; Q-1
**Acceptance criteria:**
- AC-1: When a recruiter uploads a CSV with valid rows, the system shall show a preview with one line per row.
- AC-2: If a row has an invalid email, the system shall mark that row with the reason "Invalid email".
- AC-3: If the file has more than 500 rows, the system shall reject it with "A file can have at most 500 candidates".

### PRD-2: Recruiter sends the invites
**Priority:** Must
**Source:** inputs/prd_raw.md §3
**Acceptance criteria:**
- AC-1: When the recruiter confirms, the system shall create one invite per valid row and show "N invites sent".
- AC-2: If a candidate was already invited to this job, the system shall skip the row and count it as a duplicate.
- AC-3: When an invite is created, the system shall send the candidate an email with a personal link.

### PRD-3: Candidate opens the invite link
**Priority:** Must
**Source:** inputs/prd_raw.md §4 ; Q-3
**Acceptance criteria:**
- AC-1: When a candidate opens a valid link, the system shall show the apply page with name and email filled in.
- AC-2: If the link is older than 14 days, the system shall show "This invite has expired".

### PRD-4: Export the invite list (withdrawn)
**Source:** Q-5 — PM moved export to a later release.

## 6. Business rules
- An invite link is valid for 14 days (Q-3).
- Duplicate = same email + same job (Q-4).

## 7. Non-functional
- The preview for 500 rows shows within 3 seconds.

## 8. Out of scope
- Inviting to several jobs at once. Export (PRD-4, withdrawn).

## 9. Decisions log
- Q-1 → preview before send. Q-2 → columns name,email. Q-3 → 14 days. Q-4 → email+job. Q-5 → no export.

## 10. Codebase findings
- backend: no invite table exists today (`scout_backend.md`: `backend:database/migrations` has no `*invite*`).
- frontend: job pages live under `frontend:src/pages/jobs/`.

## 11. Open questions
None.
