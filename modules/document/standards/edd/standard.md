# EDD Standard (prd suite)

The authoring standard for `outputs/edd.md` — the Engineering Design Document for a feature, in one
repo or several. This standard lives in the doc module's central standards folder
(`modules/document/standards/edd/`), next to `skeleton.md`. The EDD is published to Confluence, and
`/eureka:prd-plan` derives the step DAG from it. Its most important part is the **contract**: the
catalog of every routed endpoint, event and configuration item the feature adds or changes,
checked mechanically by `contract-check` and `prd-trace`. With several repos it is the only
interface between them. With one repo it is still written in full: Consumers is `none` or the same
label, with the caller in brackets.

**Mode: explanation plus reference.** An EDD explains the design and its reasons, and its contract tables are reference: exact, complete and dry. It holds no step-by-step instructions; `/eureka:prd-plan` makes those.

**Writing.** Follow `modules/document/standards/writing-rules.md` (English only unless two languages were asked for; rule ids W1–W51). Reviewers cite a broken rule by its id.

## 1. Sections, in this order

The EDD opens with a **header table** (no heading above it), right under the title:

| Row | Content |
|---|---|
| Status | `Draft`, `In review` or `Approved` (rule below) |
| Author | Who wrote this version |
| Reviewers | Who reviews it, by name |
| Approvers | Who must approve it, by name |
| PRD | Link to the PRD it implements |
| Stories | Link to the stories; `S-N.AC-M` in this EDD are their acceptance criteria |
| Tracking | The Jira epic and stories |

**Status rule:** `Draft` while the author is still writing. `In review` once it is sent to the
reviewers. `Approved` only when the linked PRD is `Approved`, every named approver has approved,
and none of these is left: a `<placeholder>`, "TBD", "to confirm", a `waits for Q-N` marker, or an
`Open, blocking` item.

Then these sections:

1. **Overview** — what is built, which `PRD-N` and `S-N` it implements, in one paragraph. A feature
   in milestones may use a table instead: milestone, PRD range, story range, what it adds.
2. **Goals and non-goals** — the technical goals of this design, and the technical choices a reader
   could expect but this design does not make (for example "no caching layer", "no backfill of old
   rows"). Product scope stays in the PRD's out of scope; do not repeat it here.
3. **Codebase findings** — one `###` subsection per repo label. Facts that shape the design, each
   cited `<repo>:<path>:<line>`. Say explicitly what does NOT exist yet.
4. **Architecture** — which repo owns which responsibility; a short text or mermaid diagram.
5. **External dependencies** — each outside service, team or partner this design relies on: what
   we use from it, the existing client code that calls it (cited), its limits (rate, timeout, SLA,
   quotas), its owner (who we contact when it fails), and what our system does when it is slow or
   down. "None" when there is none.
6. **Data model** — one `#### DM-N: <name>` item per schema change (see §2).
7. **Contract** — one `#### API-N` item per endpoint, `#### EV-N` per event / queue /
   websocket message, `#### CFG-N` per feature flag or environment variable (see §2).
8. **Backend design** — per backend repo: controllers, request validation, services, jobs, policies,
   events. Name the existing classes to reuse (cited). No code dumps.
9. **Frontend design** — per frontend repo: routes and pages, components, data fetching and state,
   forms and client-side validation (mirroring the server rules), and the **UX state for every error
   key** of every consumed `API-N` (loading, empty, each error).
10. **Story mapping** — for every `S-N.AC-M`: the contract items and design sections that deliver it.
    Then one row per PRD business rule `BR-N`: the design sections and contract items that enforce it.
11. **Failure modes** — `FM-N (<S-N.AC-M, BR-N or technical>): <what fails> → <what the system does>`.
12. **Security and privacy** — who may call each `API-N` and how that is enforced (middleware,
    policy, tenant check), how secrets and tokens are stored and passed, what personal data is read,
    stored or logged and for how long, and what must never appear in logs or responses. Then the
    **compliance** rules that apply (for example healthcare privacy, Fair Chance hiring, SMS consent
    and quiet hours) and how the design meets each one.
13. **Observability** — what the system records so an operator can see it working or failing: log
    lines (level and key fields, never secrets or tokens), audit records, metrics, and alerts (the
    condition, what evaluates it (cited), who receives it, and what they do first). An alert about a
    job must not depend on that job running: a stopped scheduler needs a heartbeat checked from
    outside it. Name the existing logging and alerting code to reuse (cited). "None" only when the feature
    changes nothing an operator could watch.
14. **Performance** — for every performance number in the PRD's non-functional section, how this
    design meets it (query plan, index, cache, queue, batch size). Then, for every recurring job and
    public endpoint this design adds: the expected volume and its bound (rows per run, requests per
    minute). "None" when there is neither.
15. **Blast radius** — per repo: the existing files, routes, components, jobs and migrations this
    touches, and what could regress in each.
16. **Rollout** — deploy order across repos (backend first unless stated), migrations, flags,
    compatibility in both directions (pages or clients opened before the deploy against the new
    server; old code reading rows the new code wrote), for each milestone. Name every old column the
    new code stops writing, and what old code then shows for new rows. Then **recovery** per release
    step, one of these kinds:
    - `Back (code only)`: deploy the previous image and keep the schema. Allowed only when the
      previous image still serves every URL and message already sent (links in emails, SMS and
      calendar events). State what the previous code ignores or stops doing (for example recorded
      opt-outs, a job) and how that is contained.
    - `Back (code and schema)`: run the rollback from the new image, then deploy the previous image.
      Only when nothing already sent depends on the dropped data.
    - `Forward`: fix with a new release. Required once anything already sent depends on routes or
      data the previous image lacks, and whenever undoing is riskier.
    - `Off (flag)`: turn a feature flag off; no code or schema change.
    - `None (cannot be undone)`: for effects outside our system, such as messages already sent.
    Name the migrations that cannot be undone and the data that must never be dropped.
17. **Test strategy** — per repo: a contract test for every `API-N` (status, shape, every error key),
    a test for every `EV-N` (retries, a missed run caught up), a test for every data migration,
    feature/unit tests, component tests. Test names or comments carry the `S-N.AC-M` ids they prove.
18. **Alternatives considered** — each rejected option with the concrete reason.
19. **Risks & open questions** — one line each, starting with `Risk:`, `Open, blocking:` or `Open,
    non-blocking:`, and naming an owner. Every `Open, blocking` item about the PRD has a matching
    blocking question in the PRD. `None` when there is nothing.

## 2. Contract item formats (parsed by tools — keep them exact)

```
#### DM-1: `candidate_invites` table
**Owner:** backend · **Consumers:** none
Columns: `id`, `job_id` (FK jobs, cascade), `email` (varchar 255), `token` (char 64, unique), `expires_at`.
Indexes: unique (`job_id`, `email`). Migration: new table, no backfill.

#### API-1: POST /api/jobs/{job}/invites/preview
**Owner:** backend · **Consumers:** frontend
Milestone: [M1]
Auth: `auth:sanctum` + `JobPolicy@update`; Bearer token in Authorization.
Request: multipart `file` (CSV with header `name,email`).
Response 200: `{"rows":[{"line":2,"name":"Ann","email":"ann@x.io","valid":true,"reason":null}]}`
Errors: 422 `TOO_MANY_ROWS` (> 500 data rows) · 422 `INVALID_CSV` (missing column) · 422 `VALIDATION_FAILED` (`errors.file`: missing or not CSV) · 403 `FORBIDDEN` (not the job's team).

#### API-2: GET /i/{token}
**Owner:** backend · **Consumers:** none (applicant browser, from links in email and SMS)
Auth: Public; the credential is the token in the path.
Response 200 (HTML): the invite page with the job title and an Apply button.
Response 302: to `/apply/{job}` when the invite was already used.
Errors: 404 `LINK_INACTIVE` (unknown token) · 410 `LINK_INACTIVE` (expired or revoked).

#### EV-1: `InviteCreated` → queued `CandidateInviteMail`
**Owner:** backend · **Consumers:** none
Payload: `invite_id`. Queue: `mail`. Retries: 3.

#### EV-2: command `invites:expire` (daily 03:00 UTC)
**Owner:** backend · **Consumers:** none
Payload: none. Queue: none (scheduler command). Retries: none; the next run catches up.

#### CFG-1: `INVITES_BULK_ENABLED` (env, default false)
**Owner:** backend · **Consumers:** frontend (reads it from `GET /api/features`)
```

- The heading is `#### <ID>: <METHOD> <path>` for API items (METHOD is GET/POST/PUT/PATCH/DELETE,
  path starts with `/`). `contract-check` compares exactly this method and path with the real routes.
- `**Owner:**` is ONE repo label from the working set; `**Consumers:**` lists labels or `none`.
  `prd-trace` checks that the owner repo implements the item and that consumers depend on it.
- `Auth:` names the middleware (`auth:sanctum`) or says `Public`. `contract-check` compares it.
  It ALSO says how the client carries the credential — `Bearer token in Authorization`, or `Sanctum
  SPA cookie (credentials: include, CSRF cookie from /sanctum/csrf-cookie)` — because the backend and
  the frontend step each look complete without it. (A real run: the Laravel step required
  `auth:sanctum`, the React step sent no credentials, and only the cross-repo review caught it.)
- **Milestones.** A feature shipped in milestones puts a `Milestone: [M1]` line under the Owner line.
  An item that a later milestone extends writes `Milestone: [M1]; [M3] adds <what>`, and each later
  field or error carries its tag (`[M3] 409 SLOT_TAKEN`).
  Never put a tag in a contract heading: `contract-check` reads the API heading exactly.
- **Errors.** Every error gives the status AND an error key in capitals (`403 FORBIDDEN`). A
  validation error uses `422 VALIDATION_FAILED` and names each field it covers (`errors.<field>`),
  unless a rule needs its own key. The frontend design maps each key to a UX state.
- **Pages and redirects.** An endpoint that returns HTML writes `Response 200 (HTML): <what the page
  shows>`; a redirect writes `Response 302: <target>`. Each distinct page state gets its own line.
  Each error line of a page endpoint says what the page shows, or cites the PRD AC that fixes the text.
- **Waiting text.** A contract or data-model line that depends on an `Open, blocking` item says so on
  the line: `waits for Q-N`.
- **Scheduler commands** are `EV-N` items with their schedule in the heading,
  `Payload: none; <what each run reads>` and `Queue: none (scheduler command)`.
- Examples are real JSON, short, with realistic values.

## 3. Rules

- **Grounded.** Every "existing" class, table, route or component is cited and was opened. Nothing is
  invented to look complete; an unknown is an open question.
- **Follows the codebase.** Reuse the patterns the scouts found (request classes, resources, policies,
  hooks, API client). A new pattern needs a sentence on why the existing one does not fit.
- **Covers every story AC and every PRD business rule**, recorded in Story mapping (§10).
- **No implementation plan.** No step list, no task breakdown — `/eureka:prd-plan` derives those.
- **Stable ids.** Never renumber `DM/API/EV/CFG/FM`; a dropped item keeps its id with `(withdrawn)`.
- **No secrets, honest claims.** Name where a secret lives, never its value. Claims about logs and
  storage cover every place the data goes: web server access logs and the `Referer` header for
  tokens in URLs, and provider message logs (mail, SMS) for links in messages.

## 4. Small features

Every section stays, so the review and the tools find it. For a small feature a section may be one
line: `None — <reason>` (for example "None — no new endpoints"). Reviewers do not flag a short
section as thin when its reason is true.

## 5. Ready checklist

- [ ] Header table with Status, Author, Reviewers, Approvers, PRD, Stories, Tracking; Status follows the status rule.
- [ ] All 19 sections, in order; codebase findings per repo, cited.
- [ ] External dependencies give the cited client, limits, owner and our behaviour when each is slow or down.
- [ ] Goals and non-goals are technical, not a copy of the PRD's out of scope.
- [ ] Observability names the logs, audit records, metrics and alerts; each alert has its evaluator, receiver and first action; no alert depends on the job it watches.
- [ ] Every Risks & open questions line has its prefix and an owner; each blocking PRD item has a matching PRD question.
- [ ] Every PRD performance number has a matching answer in Performance.
- [ ] Every contract item in the exact §2 format, with an owner and consumers; milestone tags on a `Milestone:` line, never in a heading.
- [ ] Every error has a status and a key; every page endpoint states its HTML or redirect responses.
- [ ] Every consumed `API-N` error key has a UX state in the frontend design.
- [ ] Every `S-N.AC-M` and every PRD `BR-N` in the story mapping.
- [ ] Blast radius and rollout per repo; deploy order and compatibility in both directions, per milestone, naming old columns the new code stops writing.
- [ ] Recovery per step with its kind; no `Back (code only)` once sent URLs or messages need the new image; each `Back (code only)` row states what the previous code ignores and the containment; irreversible migrations and never-drop data named.
- [ ] Every page endpoint error says what the page shows; every line that depends on a blocking item says `waits for Q-N`.
- [ ] A test planned for every `EV-N` and every data migration.
- [ ] Security and privacy covers access to every `API-N`, secrets, personal data in every log, and the compliance rules that apply.
- [ ] A contract test planned for every `API-N`.
