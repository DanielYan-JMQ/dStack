# Story Standard (prd suite)

The authoring standard for `outputs/stories/S-N.md`. Stories are the **product view** of the work:
they go to Jira, the team plans with them, and QA tests against their acceptance criteria. They are
NOT the implementation plan — engineering steps come later from the EDD, and one step may serve
several stories.

## 1. File format (one file per story)

```
# S-2: Recruiter sends the invites

**Covers:** PRD-2
**Repos:** frontend, backend
**Jira:** unpublished

**Story:** As a recruiter, I want to send all valid invites with one click, so that I do not invite candidates one by one.

## Acceptance criteria
- AC-1: Given a preview with 10 valid rows, when I click "Send invites", then I see "10 invites sent".
- AC-2: Given 2 of the rows were invited before to this job, when I send, then I see "8 invites sent, 2 duplicates skipped".
- AC-3: Given an invite is created, when the queue runs, then the candidate gets an email with a personal link.

## Out of scope
- Custom email text.

## Notes
- Design: <Figma link, if the PRD has one>. Depends on: S-1 (the preview).
```

- The title line is `# S-N: <title>` — short, verb-led, user-facing ("Recruiter sends the invites",
  not "Backend for invites").
- `**Covers:**` lists every `PRD-N` this story delivers (a story may cover several; every live PRD
  requirement must be covered by at least one story — `prd-trace --check stories` enforces it).
- `**Repos:**` is informational: which repos will likely change. It does not bind the plan.
- `**Jira:**` is written by `/eureka:prd-publish` (the issue key). Write `unpublished`.
- `**Story:**` — "As a <role>, I want <capability>, so that <value>". The "so that" is required.

## 2. Slicing

- **By user-visible capability, never by layer.** "Recruiter previews a CSV" is a story; "CSV parsing
  API" is not. A story usually needs both repos — that is expected.
- **INVEST**: independent where possible, valuable on its own, small enough for one sprint, testable.
- A story that needs another story first says so in `## Notes` ("Depends on: S-1").
- Keep the `S-N` numbers stable. A dropped story keeps its number: `# S-4: … (withdrawn)` and one line on why.

## 3. Acceptance criteria

- **2–8 per story** (3–8 is the healthy range; more than 8 → split the story).
- **Given / When / Then**, from the user's point of view. UI stories: what the user sees, with the
  exact text in quotes — no HTTP status codes, no error keys, no table names.
- Every AC traces to an AC or business rule of a `PRD-N` in `**Covers:**`. Do not add behaviour the
  PRD does not have; do not drop a PRD AC (it must land in some story).
- At least one failure / edge AC where the PRD has one (invalid input, duplicate, permission, expiry).
- Async effects say where they are observable ("then the candidate gets an email").

## 4. index.md

`outputs/stories/index.md` — one table row per story: `| S-N | title | Covers | Repos | Jira |`.
The author keeps it in sync; `/eureka:prd-publish` fills the Jira column through the story files.

## 5. Ready checklist

- [ ] Every live `PRD-N` covered; no story covers an unknown or withdrawn PRD id.
- [ ] Every PRD acceptance criterion appears in some story's AC (reworded to Given/When/Then is fine).
- [ ] 2–8 AC per story, user-facing, exact text, at least one failure AC where the PRD has one.
- [ ] Slices are capabilities, not layers; dependencies between stories noted.
- [ ] `index.md` matches the files.
