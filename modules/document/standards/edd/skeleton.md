# EDD: <feature name>

| | |
|---|---|
| Status | <Draft / In review / Approved> |
| Author | <name> |
| Reviewers | <names> |
| Approvers | <names> |
| PRD | <link> |
| Stories | <link> |
| Tracking | <Jira epic and stories> |

## 1. Overview
<What is built, which PRD-N and S-N it implements, in one paragraph.>

## 2. Goals and non-goals
**Goals:**
- <technical goal>
**Non-goals:**
- <technical choice this design does not make>

## 3. Codebase findings
### <repo label>
- <fact that shapes the design> (`<repo>:<path>:<line>`)
- Does not exist yet: <...>

## 4. Architecture
<Which repo owns which responsibility. Short text or a mermaid diagram.>

## 5. External dependencies
| Dependency | What we use | Existing client (cited) | Limits | Owner | When slow or down |
|---|---|---|---|---|---|
| <service, team or partner> | <API, feature> | `<path:line>` | <rate, timeout, SLA> | <who we contact> | <our behaviour> |

## 6. Data model
#### DM-1: `<table or schema change>`
**Owner:** <repo> · **Consumers:** <repos or none>
Milestone: [<M1>] (only with milestones)
<Columns, indexes, migration and backfill.>

## 7. Contract
#### API-1: <METHOD> /<path>
**Owner:** <repo> · **Consumers:** <repos>
Milestone: [<M1>] (only with milestones)
Auth: <middleware or Public>; <how the client carries the credential, e.g. Bearer token in Authorization>.
Request: <...>
Response 200: `<short real JSON>`
Errors: <status> `<ERROR_KEY>` (<when>) · 422 `VALIDATION_FAILED` (`errors.<field>`, ...) · [<M3>] <status> `<KEY>`

#### API-2: GET /<page path>
**Owner:** <repo> · **Consumers:** none (<browser, from where>)
Milestone: [<M1>]; [<M3>] adds <what> (only with milestones)
Auth: Public; <credential>.
Response 200 (HTML): <state> — <what the page shows>
Response 302: <target> (<when>)
Errors: <status> `<KEY>` (<when>)

#### EV-1: `<event>` → <listener or job>
**Owner:** <repo> · **Consumers:** <repos or none>
Milestone: [<M1>] (only with milestones)
Payload: <...>. Queue: <...>. Retries: <n>.

#### EV-2: command `<name>` (<schedule>)
**Owner:** <repo> · **Consumers:** none
Milestone: [<M1>] (only with milestones)
Payload: none; <what each run reads>. Queue: none (scheduler command). Retries: <n, or none: next run catches up>.

#### CFG-1: `<FLAG_OR_ENV>` (<env or flag>, default <value>)
**Owner:** <repo> · **Consumers:** <repos or none>
Milestone: [<M1>] (only with milestones)

## 8. Backend design
### <backend repo>
<Controllers, validation, services, jobs, policies, events. Existing classes to reuse, cited.>

## 9. Frontend design
### <frontend repo>
<Routes, components, data fetching, forms. A UX state for every error key of every consumed API-N.>

## 10. Story mapping
| Story AC or business rule | Contract items | Design sections |
|---|---|---|
| S-1.AC-1 | API-1 | 8, 9 |
| BR-1 | API-1 | 8 |

## 11. Failure modes
- FM-1 (<S-n.AC-m, BR-n or technical>): <what fails> → <what the system does>

## 12. Security and privacy
<Access to each API-N and how it is enforced; secrets and tokens; personal data read, stored or logged, and for how long; what never appears in logs or responses.>

**Compliance:** <each rule that applies and how the design meets it>

## 13. Observability
| Signal | Kind | Details |
|---|---|---|
| <name> | log · audit · metric · alert | <level and fields; or alert condition, evaluator (cited), receiver and first action> |

## 14. Performance
- <PRD number> — <how the design meets it>
- <recurring job or public endpoint> — expected <volume>; bound <rows per run / requests per minute>

## 15. Blast radius
### <repo>
- <existing file, route, component, job or migration touched> — <what could regress>

## 16. Rollout
<Deploy order, migrations, flags, old/new compatibility in both directions.>

**Compatibility** (per milestone): <old pages/clients against the new server; old code reading new rows>

**Recovery:**
| Step | Kind | How | Cannot be undone / never drop |
|---|---|---|---|
| <release step> | <Back (code only) / Back (code and schema) / Forward / Off (flag) / None (cannot be undone)> | <action, in order; what the old code then ignores, and the containment> | <irreversible part> |

## 17. Test strategy
### <repo>
- Contract test for API-<n>: <status, shape, every error key> (S-<n>.AC-<m>)

## 18. Alternatives considered
| Option | Why not |
|---|---|
| <option> | <concrete reason> |

## 19. Risks & open questions
- Risk: <risk> — <owner>
- Open, blocking: <question> — <owner> (matching PRD question: Q-<n>)
- Open, non-blocking: <question> — <owner>
