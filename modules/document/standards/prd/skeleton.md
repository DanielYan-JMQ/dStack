# PRD: <feature name>

| | |
|---|---|
| Status | <Draft / In review / Approved> |
| Owner | <product owner> |
| Author | <who wrote this version> |
| Approvers | <names> |
| Target release | <release or milestone> |
| Tracking | <Jira epic and stories> |

## 1. Problem & goal
<One paragraph: the problem, who has it, what "done" looks like.>
<Why now: one or two lines.>

## 2. Success metrics
| Metric | Baseline | Target | How measured | Checked |
|---|---|---|---|---|
| <what is measured> | <today, or unknown> | <target> | <source> | <when> |
| Guardrail (only when needed): <what must not get worse> | <today> | <not worse than today> | <source> | <when> |

## 3. Release criteria
- [<M1>] <condition checkable on release day>
- [<M2>] None — <reason>

Release method: <all companies / feature flag / pilot companies first>.
Who is told: <support, customers, partners, or nobody>.

## 4. Users & roles
| Role | What they may do |
|---|---|
| <role> | <permissions in this feature> |

## 5. User flows
### <Flow name> (<M1>)
Design: <Figma frame, wireframe or screenshot link, or "No design yet">

1. <step, as the user experiences it>

## 6. Assumptions
- A-1: <assumption> (Q-<n>, assumed; affects PRD-<n>)
- A-2: <assumption> (no question needed: <reason>)

## 7. Requirements

### PRD-1: [<M1>] <title>
**Priority:** Must | Should | Could
**Source:** <inputs/prd_raw.md §n, Jira story, customer request, or Q-n>
**Acceptance criteria:**
- AC-1: When <trigger>, the system shall <observable result>.
- AC-2: If <unwanted condition>, the system shall <observable result>.

## 8. Business rules
- **BR-1 <name>.** <limit, calculation, time window or state rule, with exact numbers> (<source>)

## 9. Non-functional
<Only constraints that apply. Performance with a number.>

## 10. Dependencies & risks
| Dependency or risk | Owner | If not met |
|---|---|---|
| <what we need from outside, or what could stop it> | <team, partner, provider> | <effect> |

## 11. Out of scope
- <what this feature does not do>

## 12. Decisions log
Confirmed decisions only.
- Q-<n> → <decision> (<who>)
- <source, e.g. Epic PROJ-n> → <decision> (<who>)

## 13. Codebase findings
### <repo>
- <fact in business language> (`<repo>:<path>:<line>`)
- <does not exist: what> (`<repo>:<path where it would be>` or `<search>` → no match)

## 14. Open questions
- Q-<n> (blocking) — <question that blocks approval> — <owner>
- Q-<n> (non-blocking) — Confirm A-<n>: <assumed answer> — <owner>
