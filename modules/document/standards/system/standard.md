# System Doc Standard

The standard for a **system doc**: it documents a system or feature that is already built. The code
exists and the work is done. Readers are colleagues who need to use, support, run or change it. The
doc is written locally first and is most often published to Confluence. This standard lives in the doc module's
central standards folder (`modules/document/standards/system/`), next to `skeleton.md`.

**Mode (Diátaxis): reference.** A system doc describes what is built, for lookup: dry, complete and sure. Explanation of why goes in a short design-decisions part; steps to repeat go to a runbook and are linked.

**Writing.** Follow `modules/document/standards/writing-rules.md` (English only unless two languages were asked for; rule ids W1–W51). Reviewers cite a broken rule by its id.

The shape comes from several public doc systems: Stripe (voice, lead sentence, diagram first), GitLab
and Cloudflare (one topic type per section, troubleshooting last), AWS service guides (security,
operations and limits as fixed sections), arc42 (runtime view and design decisions), and Google
(owner and freshness on every doc).

**Core principle:** describe the system as it is now, for a reader who has to work with it tomorrow.
Not how it was built, and not what it might become.

## 1. When to use it

| Use a system doc | Use another type |
|---|---|
| The feature is merged and running, at least on one environment | Not built yet, deciding what to build → `prd` |
| Readers need to understand, support, operate or extend it | Not built yet, deciding how to build it → `edd` or a design doc |
| One system or one feature with a clear boundary | One decision and its reasons → `adr` |
| | One task, step by step, with nothing else → `howto` |
| | What happened and when → `history` |

## 2. Sections, in this order

Each section is **required**, **conditional** (required when its condition is true) or **optional**.
A conditional or optional section that does not apply is left out completely: never an empty section,
never "None". Every section left out is listed in `meta.json` under `omitted`, with a one-line reason,
so a reviewer can tell "does not apply" from "forgotten".

1. **Title and lead sentence** (required) — the title names the system. One sentence under it says
   what the system does for the reader: "Coordinators open ATS pages inside the PartnerHub portal, already
   signed in." No heading above the lead sentence.
2. **Status table** (required) — a two-column table. Required rows: Status (one of `Live on
   production`, `Live on <environment> only`, `Retired`), Owner (a person or team), Verified against (repo, branch,
   commit and date the doc was checked against), Audience, Visibility (`internal`, `partner` or
   `public`). Add a Tracking row (Jira keys or epic) when tracking keys exist. The table copies these
   values from `meta.json` (§7). Nothing else goes in this table.
3. **Overview** (required) — what the system is, why it exists, and who uses it. Then its main parts,
   one line each: what each part does. 1–3 short paragraphs plus an optional list of parts.
4. **How it works** (required) — numbered steps for the main path. Add one diagram before the steps
   when the system has more than two parts or a flow that is not obvious from the steps. Use a
   sequence diagram for a flow, or a C4 context or container view for structure. Write diagrams in
   Mermaid; publish converts them to an image when the target cannot render Mermaid. Failure paths go
   to Troubleshooting or to a concept, not here.
5. **Concepts** (optional) — one `###` section per idea the reader must understand (for example
   accounts, linking, sessions, tenancy). Each says what the system does, and why in one or two
   sentences. One idea per section. A concept is selective: it explains what matters and skips the rest.
6. **Tasks** (optional) — one `###` section per common job a reader does with the system: set it up,
   turn it on for a customer, rotate a secret, add an office. Each task starts with a `**Needs:**`
   line naming the role or access needed, then numbered steps, then a one-line result ("The office now shows in
   the dropdown"). A task longer than ~10 steps, or used without the rest of the doc, becomes its own
   `howto` doc and is linked here.
7. **Reference** (required) — lookup tables for the surfaces the system has: configuration and
   environment variables, endpoints, messages, data (tables and key columns), events and jobs,
   permissions and roles, error codes and messages, limits and timeouts. Each table states its scope
   in one line above it when the scope is not the whole surface ("Keys the SSO flow reads; the full
   list is in `config/partnerhub.php`"). Within that scope it lists every item, with the same columns for
   every row. Never shorten a table to make the page shorter: move the whole table to a child doc.
8. **Security and access** (conditional: the system handles credentials, tokens, personal data, or
   access rules) — who can use what, and how that is enforced; how secrets are stored (name the
   store, never the value); what personal data is read, stored or logged, and for how long.
9. **Operations** (conditional: the system needs monitoring, scheduled work, operator response, or a
   deploy step that differs from normal) — log lines and their key fields, audit records, alerts
   (condition and who receives them), scheduled jobs and their times, queues, deploy and rollback
   notes that differ from normal, and who to escalate to.
10. **Limitations and known issues** (optional) — what the system does not do, hard limits (sizes,
    rates, timeouts), and known defects with their tracking key.
11. **Open items** (conditional: Status is not `Live on production`) — a table of what is missing
    before the system is fully live: item, owner, tracking key. State the unmet condition ("PartnerHub has
    not confirmed that `global_user_id` is stable"), not a plan, a date or a promised fix. Remove the
    section when the list is empty. One unmet condition per row: a row that lists several things
    splits into one row each.
12. **Design decisions** (optional) — choices where a real alternative was considered and rejected,
    and that a maintainer would otherwise question or undo. One short paragraph each: the choice, the
    reason, the option not taken. Link an ADR when one exists. A concept that depends on a decision
    gives the reason in one sentence and links here. This is not a build history.
13. **Troubleshooting** (optional) — the last section before Related documents. One `###` entry per
    symptom: the symptom as the user or operator sees it, then **Cause:** and **Fix:**. Move it to a
    child doc when it makes the page hard to scan (see §4).
14. **Related documents** (conditional: related documents exist) — links, one per line, each with a
    few words on what it holds.

## 3. Writing rules

- **Present tense, current state.** "The server checks the token", not "We added a check". No
  phases, timelines, "first we tried", "this was changed to", or "X has been told". Dates appear only
  in the status table.
- **Accurate to the code.** Every fact matches the code at the commit in the status table. When the
  writer is not sure, the writer checks the code or leaves the fact out. Nothing is invented to look
  complete, including reference rows.
- **Big picture first, exact details after.** Sections 1–4 are readable by a non-engineer: no env
  keys or class names there. Route and message names are allowed in How it works when they label a
  step. Exact names live mainly in Reference, Security and Operations.
- **Code references are for lookup, not decoration.** Name a file or class when the reader will
  search for it. No `path:line` citations in prose; a reference table may have a "Where" column.
- **Each fact has one home.** State a fact fully once, in its home section: values (limits,
  timeouts, retention, defaults) live in Reference; behaviour and its reason live in Concepts or
  Design decisions. Other sections may name the fact in one clause and link to it. They never repeat
  the value. Do not repeat what another doc says: link to it. When a fact could live in two places:
  - A value set by a config key lives in Configuration. Other tables (for example Limits) name the
    key and do not repeat the number.
  - A status code or error lives in the endpoint or error table. Other tables link to it.
  - An unmet go-live condition lives in Open items. Limitations holds only what stays true after
    go-live, or the effect the reader sees today, with a link to the open item.
- **Keep the reason with the rule.** A "must" in a table keeps its reason ("Must be `none`, so the
  browser sends the cookie inside the iframe").
- **Tables:** each row is one item (a key, an endpoint, an event, a condition); each column is one
  attribute, the same for every row. One item per row: never join two keys in one cell.
- **Callouts are rare.** Use `> **Note:**` only for a warning the reader must not miss, at most
  three per doc.
- **No template voice.** These read as AI-written and are not allowed:
  - sentences that count parts ("The system has six parts:", "Three things make this work:")
  - benefit sentences with no fact ("Nobody types a second password, and …")
  - lists of bold labels where two sentences of prose would do
  - closing summaries that repeat the section
  - notes about the doc itself or about publishing ("On Confluence this becomes a child page")
- **The writing rules** (`modules/document/standards/writing-rules.md`) **and no AI attribution**.

## 4. Size, child docs and audience

- **Size:** there is no word limit. The size follows the size of the system. Move whole Reference
  tables or Troubleshooting to child docs only when the page becomes hard to scan, or when another
  doc needs to link to that part on its own.
- **Child docs:** a child doc is its own doc folder next to the parent, named `<Parent> — <Part>`,
  for example `PartnerHub Embedded SSO — Troubleshooting`. The parent keeps the section heading and one
  link line. Publish creates it as a child page of the parent. Locally and remotely the content is
  the same; there is no publish-only splitting.
- **Audience and visibility:** a doc with Visibility `internal` may hold every section. When a
  partner or the public must read about the system, write a separate doc with Visibility `partner`
  or `public`, named `<System> — Partner Guide`. It holds only: the lead sentence, the status table,
  Overview, How it works, the shared contract in Reference (messages, endpoints, errors, limits),
  the partner-facing rules from Security (allowed origins, token handling), Limitations, and Open
  items. It never holds internal tasks, operations, data tables, secrets
  stores or internal configuration. The internal doc links to it.

## 5. Ready checklist

- [ ] Title names the system; a single lead sentence says what it does for the reader.
- [ ] `meta.json` has every §7 field, and the status table matches it.
- [ ] Status table has Status, Owner, Verified against, Audience, Visibility, and Tracking if keys exist.
- [ ] Overview, How it works, and Reference are present; sections are in the order of §2.
- [ ] Each conditional section is present when its condition is true.
- [ ] No empty section and no "None"; every section left out is listed in `meta.json` `omitted` with a reason.
- [ ] Each concept covers one idea; each task starts with `**Needs:**` and ends with its result.
- [ ] Each reference table states its scope if partial, lists every item in scope, one item per row.
- [ ] Each fact has one home, per the tie-breakers in §3; no value is repeated in another section.
- [ ] Open items state unmet conditions only, one per row: no dates, no plans.
- [ ] Troubleshooting is last before Related documents, each entry symptom → Cause → Fix.
- [ ] No history, no template voice, no notes about the doc itself.
- [ ] A `partner` or `public` doc holds only the sections §4 allows.
- [ ] Every fact checked against the code at the recorded commit; no secret values anywhere.

## 6. Review

The reviewer reads this standard, the draft, its `meta.json`, and the code at the commit in the
status table. The reviewer first lists findings, then derives the scores from them. Each finding
names the one score it affects.

**Finding severity:**

| Severity | Meaning |
|---|---|
| P1 | A wrong fact, a missing required or conditional section, a secret value, or internal detail in a `partner` or `public` doc |
| P2 | A reader would be misled or blocked: a missing fact they need, a repeated value that can drift, a rule of §2–§4 broken |
| P3 | Wording, order inside a section, or a small style point |

**Scores** (1–10), each derived from the findings that touch it:

| Score | What it measures |
|---|---|
| accuracy | Every fact matches the code at the recorded commit. Wrong or unsupported claims are cited `path:line` |
| structure | Sections, order, conditions and the one-home rule follow §2–§4 |
| no_history | No phase history, timelines, build logs or dates outside the status table |
| readability | Simple English, one idea per sentence, big picture before details |
| no_ai_feel | Reads as written by the owner: none of the template voice in §3, no filler, no hedging |
| usefulness | A colleague can support, run or change the system from this doc |

**Anchors**, per score, from the findings tagged with it: 10 = no findings. 9 = P3 findings only.
8 = one P2. 7 = two or more P2. 6 = one P1. 4–5 = two or more P1. 1–3 = the doc is unsafe or unusable.

**Code not read:** if the reviewer cannot read the code at the recorded commit, accuracy is
`not checked` and the verdict cannot be PASS.

**Pass:** no P1 and no P2 findings, so every score is 9 or more. The output is `SCORES`,
`VERDICT: PASS|REVISE`, and findings as
`[P1|P2|P3][<score>] section — problem — evidence — exact fix text`.

## 7. `meta.json`

Each doc folder holds a `meta.json`. For a system doc it has these fields:

| Field | Content |
|---|---|
| `type` | `"system"` |
| `status` | The Status value of the status table |
| `owner` | The owner, as in the status table |
| `verified` | `{"repo", "branch", "commit", "date"}`: the code version the doc was checked against |
| `audience` | List of reader groups |
| `visibility` | `"internal"`, `"partner"` or `"public"` |
| `tracking` | List of Jira keys; empty when there are none |
| `composed` | Date and time the doc was composed or last updated |
| `sources` | What the doc is based on: repos with branch and commit, Jira keys, other docs and files |
| `omitted` | List of `{"section", "reason"}` for each section left out |
| `published` | List of `{"target", "url", "version", "date"}` for each remote copy |

The status table is copied from `status`, `owner`, `verified`, `audience`, `visibility` and
`tracking`. When they differ, `meta.json` wins and the table is regenerated.
