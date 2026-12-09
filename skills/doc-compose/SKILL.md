---
name: doc-compose
description: Writes or updates one local document to its central standard (a guide, a system doc, or a PRD/EDD/spec outside agora). Asks only what is missing, then one orchestrator subagent writes, checks and optionally reviews it. Not for docs inside a bigger skill; those call doc-write.
---

# doc-compose — one document, written to its standard

**Level:** bigger skill. It asks, prepares and decides. Its orchestrator runs the small skills
`/eureka:doc-write` (writing) and `/eureka:review-round` (reviews and review loops). Another bigger skill that needs a doc calls `doc-write` directly.

It writes **locally only**: the vault in `.env` (`EUREKA_DOC_VAULT`) or another folder. All file work
goes through `doc-store` (on PATH, prints JSON); nobody writes inside a doc folder by hand.

## Parameters

Parameters and words can be mixed; a parameter wins.

| Parameter | Meaning |
|---|---|
| `--type` | a folder in `modules/document/standards/` (`guide`, `system`, `prd`, `edd`, `spec`). Required |
| `--title` | doc title, folder and file name. Required |
| `--source kind:ref` (repeat) | `chat:this[@<from>-<to>]` (times `YYYY-MM-DD HH:MM`), `chat:<transcript>`, `code:<repo>` (`.` = current), `jira:<KEY>`, `file:<path>`, `url:<link>`, `text:<pasted>`. At least one |
| `--dest` | destination folder; default the vault |
| `--lang` | `en` (default) or `en+zh`, only when asked for in words ("bilingual", "中英") |
| `--focus "<text>"` | what to stress |
| `--update <path>` / `--new` | update that doc / fail if the title exists. Neither: an exact-title doc is updated |
| `--review` | `self` (checklist only, default), `pair` (two reviewers report), `loop:N` (fix P0/P1, up to N rounds), `none` |
| `--reviewers a,b` | names in `modules/review/reviewers.json`; default its default pair |
| `--mode` | `ask` (default for a person) or `write` |

Free words map to parameters: a folder → `--dest`; a file → `file:`; a Jira key → `jira:`; "this
chat" → `chat:this`; "this repo" → `code:.`; pasted notes → `text:`; who the doc is for ("for my
team", "to report to my manager") → `--focus`.

## Which mode runs

- **`--mode write`** (or `--brief <file>`): you are the orchestrator. Ask nothing, dispatch nothing.
  Read `orchestrator.md` in this skill's folder and follow it in place; return its result.
- **Otherwise:** run "Ask" below, then dispatch one orchestrator subagent.

## Ask (a person's call only)

1. `doc-store config` gives `vault`, `types`, `default_pair`, `last` (last type and destination).
2. **One dialog** (`AskUserQuestion`, at most 4 questions, last-used choice first, "(Last used)") for
   only what is still missing, in this order: `Doc type` (guide, system, last used, prd), `Sources`
   (multiSelect: this chat, this repo, real candidates you see), `Destination` (last used, a fitting
   vault folder, this repo's `docs/`), `Review` ("No review (Recommended)" → `self`, `pair`,
   `loop:2`). Take the title from the request's words. For `chat:this`, run `doc-store chat locate`;
   if it says `"guessed": true`, ask which transcript, one option per candidate.
3. `doc-store similar --dest … --title … --type …`. When it lists hits, ask: "Update <title>" (up to
   3) or "Create a new doc" (another title when the exact title exists in that folder).
4. `doc-store prepare … --dry-run`. Show two lines: the title and type, and the file path with what
   happens to an old version. Do not ask again.
5. `doc-store workdir --title "<title>"`; write `brief.json` there (format in `orchestrator.md`).
   For `chat:this`, fill `transcript`, `session_short`, `since`, `until` with full dates.
6. Dispatch one subagent (`general-purpose`): "Read `<this skill's folder>/orchestrator.md` and
   follow it with the brief at `<workdir>/brief.json`. Do not ask questions. Return only its result
   block." Tell the user in one line it is running; a review takes 10–25 minutes.
7. Show the result's text part as it is. A loop can return `needs input`: for `questions`, ask them
   (at most 4 per dialog) and send "Answers: [<id>] <answer> …; continue the loop." to the same
   subagent (SendMessage); for `stop`, ask
   `Review stop`: "Another round", "Accept as follow-ups" or "Stop", and send the choice.
8. Later changes or a review request go to the same subagent. If SendMessage fails, dispatch a new
   orchestrator with the same brief, `existing` = the doc, `step` = `"review"` for a review, and the
   answers or requests in `changes`.

## Rules for every doc

- The writing rules in `modules/document/standards/writing-rules.md`.
- No AI attribution anywhere. Reviewer names stay in `_reviews/` and `meta.json`, never published.
- No secret values. `doc-store write` refuses a draft with a secret or attribution line; reviewers read redacted copies.
- Never delete a doc; `doc-store write` keeps the old text in `_versions/`.

Not built yet: `/eureka:doc-publish` and the `doc-index` script.
