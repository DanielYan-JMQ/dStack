# PRD Standard (prd suite)

The authoring standard for `outputs/prd_final.md`. It lives in the doc module's central standards
folder (`modules/document/standards/prd/`), next to `skeleton.md`. The revised PRD is read by the PM and the team
(it is published to Confluence), and every later stage cites its `PRD-N` numbers. So it has ONE
fixed shape, and it describes **what** the product does, never **how** it is built.

**Mode: explanation of a decision.** A PRD says what the product does and why, for the people who sign it off. It holds no build steps and no design.

**Writing.** Follow `modules/document/standards/writing-rules.md` (English only unless two languages were asked for; rule ids W1–W51). Reviewers cite a broken rule by its id.

## 1. Sections, in this order

The PRD opens with a **header table** (no heading above it), right under the title:

| Row | Content |
|---|---|
| Status | `Draft`, `In review` or `Approved` (rule below) |
| Owner | The product owner who decides scope (for example the PM) |
| Author | Who wrote this version |
| Approvers | Who must approve it, by name |
| Target release | A release name, or the milestones in order (`M1 → M2`), not a promise date |
| Tracking | The Jira epic and stories |

**Status rule:** `Draft` while the author is still writing. `In review` once it is sent to the
approvers. `Approved` only when every named approver has approved and none of these is left: a `<placeholder>`,
"TBD", "to confirm", an inline `[Q-N]` marker, or a blocking open question. The owner's approval
confirms every assumption still in Assumptions; the author then moves them to the Decisions log.

Then these sections:

1. **Problem & goal** — one paragraph: the problem, who has it, what "done" looks like. End with
   one or two lines on **why now**: what makes this worth doing at this point (a customer, a
   deadline, a cost, a dependency).
2. **Success metrics** — how the team knows the feature worked after release, not only that it
   shipped. Per metric: what is measured, the baseline today (or "unknown"), the target, how it is
   measured, and when it is checked. For example: "share of coordinators who open applicants from
   PartnerHub: baseline 0, target 80% of active coordinators, from the sign-in audit table, 30 days after
   launch". Use 1–3 outcome metrics. If nothing can be measured, say why in one line. Add one
   **guardrail** metric, on top of the outcome metrics, when the feature could make something else worse ("applicant SMS complaints stay below
   today's rate").
3. **Release criteria** — what must be true before the feature may ship, and how it is released.
   Each criterion is checkable on the day ("the scheduler runs on production", "the calendar
   invitation opens in Gmail, Outlook and Apple Mail"). With milestones, each criterion starts with
   the milestone it gates (`[M1]`); a criterion that gates several milestones is repeated once
   per milestone. A milestone with no gate says so: `[M3] None — <reason>`. Then one line on the release method (all companies at once, a
   feature flag, or named pilot companies first), and one line on who must be told at release
   (support, customers, partners, or "nobody").
4. **Users & roles** — every role that touches the feature, and what each one may do.
5. **User flows** — numbered steps per main flow, as the user experiences them. Each flow links
   the design it follows (Figma frame, wireframe or screenshot), or says "No design yet".
6. **Assumptions** — one line each: `- A-N: <assumption> (Q-N, assumed; affects PRD-N)`, or
   `- A-N: <assumption> (no question needed: <reason>)`. An answer may stay assumed only when a
   wrong answer would change one cited `PRD-N` or `BR-N`, and no scope, no milestone, and no data
   that is stored or sent. Any other open answer is a blocking question in Open questions, and the
   text that depends on it carries `[Q-N]`. An assumed answer stays here until the owner confirms
   it; then it moves to the Decisions log.
7. **Requirements** — `### PRD-N: <title>` blocks (format in §2).
8. **Business rules** — one block each: `- **BR-N <name>.** <rule> (<source>)`. Limits, calculations, time
   windows, state rules, with exact numbers.
9. **Non-functional** — only constraints that really apply (performance with a number, auth,
   tenancy, retention, a11y). No boilerplate lists.
10. **Dependencies & risks** — what the feature needs from outside this team, and what could stop
    or delay it. One line each: the dependency or risk, its owner (a team, a partner such as PartnerHub, a
    provider, legal or compliance), and what happens if it is not met. Every row has a real owner;
    an accepted risk names who accepted it ("Acme engineering, accepted"). Our own code belongs in
    Codebase findings, not here.
11. **Out of scope** — explicit.
12. **Decisions log** — only confirmed decisions, one line each: `Q-N → <decision> (<who>)` for a question
    from the list, or `<source> → <decision> (<who>)` for a decision made elsewhere (for example
    `Epic PROJ-316 → Named interviewer only (Sam)`).
13. **Codebase findings** — facts about the current system that shape this PRD, per repo, each cited
    as `<repo>:<path>:<line>` (from the scouts). Business language: "invites are not stored today",
    not a code tour. A "does not exist" fact cites the file where it would be, or the search that
    found nothing (`grep -r "STOP" app/` → no match).
14. **Open questions** — one line each: `- Q-N (blocking | non-blocking) — <question> — <owner>`,
    or `None`. One `Q-N` per line. Every assumed `Q-N` from Assumptions is listed here as
    non-blocking. Every blocking item the EDD raises about this PRD is listed here as blocking.

## 2. Requirement format

```
### PRD-3: Candidate opens the invite link
**Priority:** Must | Should | Could
**Source:** inputs/prd_raw.md §4 ; Q-3
**Acceptance criteria:**
- AC-1: When a candidate opens a valid link, the system shall show the apply page with name and email filled in.
- AC-2: If the link is older than 14 days, the system shall show "This invite has expired".
```

- **Numbered and stable.** Never renumber a `PRD-N` or an `AC-M` inside it. A dropped requirement
  keeps its number with `(withdrawn)` in its title and one line on why; a dropped criterion becomes
  `AC-M: (withdrawn) — <reason>`. New ones are added at the end.
- **Milestones.** A feature shipped in milestones tags each `PRD-N` title with its milestone:
  `### PRD-3: [M1] Candidate opens the invite link`.
- **Traceable.** `**Source:**` names one or more inputs it comes from: a part of
  `inputs/prd_raw.md`, a Jira epic or story, a customer request, or a `Q-N` answer. A requirement
  with no source is invented — remove it or ask.
- **One requirement per block.** Two unrelated behaviours → two blocks.
- **1–6 acceptance criteria**, in EARS form: "When <trigger>, the system shall <observable result>."
  Variants: "While <state>, when …" and "If <unwanted condition>, the system shall …". At least one
  happy-path AC and at least one failure AC where failure is possible.
- **Behaviour only.** No table names, endpoints, frameworks or libraries in requirements. Those
  belong to the EDD.
- **Testable and exact.** Numbers and limits are exact. Quote the exact user-visible text when the
  wording itself matters (an error the user must act on, legal, compliance or partner wording);
  otherwise state the meaning ("shows that the link has expired"). Never "appropriate error",
  "fast", "user-friendly".
- **Calculations in the AC** — rounding, time zones, what counts as a duplicate.

## 3. Other ids

- **Business rules** are `BR-N`, **assumptions** are `A-N` (with a hyphen), **decisions** cite their
  `Q-N`. All are stable and never renumbered. A withdrawn one keeps its id:
  `- **BR-N (withdrawn).** <reason>` or `- A-N: (withdrawn) — <reason>`.
- Amendments that the `amend` tool appends use `A<N>` without a hyphen (`A14`). Never cite an
  amendment as an assumption or the other way round.

## 4. Questions and markers

- Anything the author cannot settle from the raw PRD, the answers so far, or the scouts becomes a
  question in `outputs/questions.md` (format: see the author rules). Each question carries a
  **recommended answer with evidence** — a scout fact, or a stated product reason.
- Text that depends on an unanswered question carries an inline marker `[Q-N]`.
- At the pipeline's sign-off, no marker may point at a blocking question that is still open or
  `ask-pm` (waiting for the PM). At `Approved`, no marker is left at all.

## 5. Small features

Every section stays, so the review and the tools find it. For a small feature a section may be one
line: `None — <reason>` (for example "None — no outside dependency"). Reviewers do not flag a short
section as thin when its reason is true.

## 6. Ready checklist

- [ ] Header table with Status, Owner, Author, Approvers, Target release, Tracking; Status follows the status rule.
- [ ] All 14 sections present, in order.
- [ ] Problem & goal ends with why now; 1–3 outcome metrics (plus a guardrail when needed), each with baseline, target, method and
      check date (or one line on why nothing can be measured).
- [ ] Release criteria are checkable on the day, tagged by milestone, with the release method and who is told.
- [ ] Each user flow links its design or says "No design yet".
- [ ] Dependencies & risks name a real owner and the effect of each item.
- [ ] Every `PRD-N` has a source, a priority, and 1–6 EARS AC incl. a failure AC where possible.
- [ ] No implementation detail in requirements.
- [ ] Every number is exact; user-visible text is quoted where the wording matters.
- [ ] `PRD-N`, `AC-M`, `BR-N` and `A-N` are stable; withdrawn items keep their numbers.
- [ ] Every assumption cites its question and the one `PRD-N` or `BR-N` it affects, or says why no
      question was needed; none affects scope, a milestone, or stored or sent data; only confirmed
      decisions are in the decisions log.
- [ ] Every open question is one `Q-N` per line, marked blocking or non-blocking, with an owner; every
      assumed `Q-N` is listed as non-blocking.
- [ ] Codebase findings are cited `<repo>:<path>:<line>`; an absence cites where it would be or the search.
- [ ] No `[Q-N]` marker on a blocking question that is open or `ask-pm`; at `Approved`, no marker at all.
