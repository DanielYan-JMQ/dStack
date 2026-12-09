<!--
Skeleton for a system doc. Before you finish:
- Delete every optional or conditional section that does not apply. Never leave a placeholder heading.
- List each deleted section in meta.json under "omitted", with a one-line reason.
- Delete this comment.
-->
# <System name>

<One sentence: what the system does for the reader.>

| | |
|---|---|
| Status | <Live on production / Live on <environment> only / Retired> |
| Owner | <person or team> |
| Verified against | <repo> `<branch>` @ `<short commit>`, <YYYY-MM-DD> |
| Audience | <who reads this> |
| Visibility | <internal / partner / public> |
| Tracking | <Jira keys or epic — delete the row if there are none> |

## Overview

<What it is, why it exists, who uses it.>

- **<Part>** — <what it does>

## How it works

```mermaid
<sequence diagram for a flow, or C4 view for structure — only when more than two parts or a non-obvious flow>
```

1. <Main-path step>

## Concepts

### <Idea>
<What the system does about it. Why, in one or two sentences, or a link to Design decisions.>

## Tasks

### <Job the reader does>
**Needs:** <role or access>

1. <step>

Result: <what the reader sees when it worked>.

## Reference

### Configuration
<Scope line, only if the table is partial.>

| Key | Where | Default | Meaning |
|---|---|---|---|
| `<KEY>` | <.env / DB / config file> | <value> | <one line, with the reason for any "must"> |

### Endpoints
| Method | Path | Auth | Purpose |
|---|---|---|---|
| <GET> | `<path>` | <middleware> | <one line> |

### Errors
| Code or message | Meaning | What happens |
|---|---|---|
| <code> | <meaning> | <behaviour> |

### Limits and timeouts
| Item | Limit |
|---|---|
| <step or resource> | <value> |

## Security and access

<Who can use what and how it is enforced. Where secrets are stored (the store, never the value). Personal data read, stored or logged, and for how long — link to the retention value in Reference.>

## Operations

| Signal | Kind | Details |
|---|---|---|
| <name> | log · audit · alert · job · queue · command · table | <fields, condition and receiver, or schedule> |

- **Deploy notes:** <only what differs from a normal deploy>
- **Escalation:** <who to contact>

## Limitations and known issues

- <hard limit or lasting gap>
- <known defect> (<tracking key>)

## Open items

| Item | Owner | Tracking |
|---|---|---|
| <unmet condition, no date or plan> | <owner> | <key> |

## Design decisions

### <Choice>
<The choice, the reason, the option not taken. Link the ADR if one exists.>

## Troubleshooting

### <Symptom as the user or operator sees it>
**Cause:** <cause>

**Fix:** <fix>

## Related documents

- [<title>](<link>) — <what it holds>
