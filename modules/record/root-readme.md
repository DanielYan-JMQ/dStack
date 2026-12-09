# eureka records

This folder holds every eureka record on this machine. The `record` tool in eureka-stack writes it.
Edit nothing here by hand, except to read it. Module doc: `modules/record/README.md` in eureka-stack.

| Folder | What it holds |
|---|---|
| `sessions/` | the conversation of every Claude session: your messages and the AI's visible replies, one Markdown file per session, plus `index.jsonl` |
| `events/` | typed records (decisions, evidence, facts, findings, questions, amendments, lessons, notes), one JSON line each, one file per month |
| `evidence/` | copies of evidence files, kept when the original may be deleted |
| `archive/` | files that `/eureka:record-archive` compressed; the tools still read them |
| `.state/` | the tool's own bookkeeping: sync offsets, id counters, locks, the sync error log |

Nothing in eureka deletes or compresses data here on its own. Only `/eureka:record-archive`, which
you start yourself, compresses old files.
