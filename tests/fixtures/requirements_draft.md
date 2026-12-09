# Requirements — Team Notes CSV Export

**Summary:** Team leads can export their own team's notes to CSV.
**Who for:** team leads. **Success:** a lead downloads a CSV containing only their team's notes.
**Out of scope:** PDF export, scheduled/recurring exports.

## Phase 1 — Export team notes

### Story 1.1 — Export my team's notes to CSV

As a team lead, I want to export my team's notes to CSV, so that I can share them offline.

**References:** raw input §2 ("leads keep asking for offline copies")

**Acceptance Criteria**
- AC1: Given I am a team lead, when I request an export for my team, then I receive a CSV file containing only notes that belong to my team.
- AC2: Given I am not a team lead, when I request an export, then the request is denied with a permission error.
- AC3: The export is produced from a pivot table and written to an S3 folder before download.
