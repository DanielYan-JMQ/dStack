---
name: jira-to-agora
description: Use when the user gives a Jira ticket key or URL (bug, story, task, new feature) and wants to start an Agora feature from it — "start agora from PROJ-123", "pull PROJ-123 into agora", "init agora for this ticket", "/eureka:jira-to-agora". Also use when Jira content is needed but this session has no Atlassian tools, or the Atlassian connector says "not authenticated" under the personal profile.
---

# jira-to-agora — Jira ticket → new Agora feature folder

## Overview

The Atlassian connector is logged in only on the **company** Claude profile (`~/.claude`).
This session usually runs under the personal profile (`CLAUDE_CONFIG_DIR=~/.claude-personal`),
so it cannot read Jira itself. `scripts/fetch-jira.sh` starts a headless company-profile
Claude with read-only Atlassian tools and prints the ticket as Markdown. The skill then
scaffolds `docs/agora/<slug>/` with `/eureka:sdd-init` or `/eureka:prd-init` and puts the ticket into
`inputs/requirements.md`.

**Read-only on Jira.** This skill never creates, edits, transitions or comments on an issue.

To **write** a page to Confluence from a personal-profile session, use the `confluence-publish` skill (same company-profile child-process pattern, `scripts/publish-confluence.sh`).

## Arguments

```
/eureka:jira-to-agora <KEY|URL> [--intake-only]
```

- **`--intake-only`** — run steps 1-5 and 8 only. **Do not pick a suite, do not scaffold, do not
  write any file into `docs/agora/`.** Return the fetched ticket text, the kind (bug/feature), the
  proposed slug, and the already-built check, and stop.

  `/eureka:orchestrator` always calls this mode: it scaffolds itself in its own step 4, after it has
  grouped several tickets into features. Without this flag you would scaffold a folder the
  orchestrator then tries to scaffold again, and each init skill refuses a non-empty folder — so
  every orchestrated run would stop on its first ticket.

## Flow

1. **Get the key.** Accept `PROJ-123` or a `…/browse/PROJ-123` URL. Run from the target repo
   (git root must have `docs/agora/`; if not, tell the user to run `/eureka:setup` first).
2. **Check for an existing folder.** `ls -d docs/agora/<key-lowercase>-* docs/agora/<key-lowercase>`.
   If one exists, stop and ask: reuse it, or make a new one.
3. **Fetch** into the scratchpad (takes 1-3 minutes):
   ```bash
   fetch-jira PROJ-123 <scratchpad>/jira-PROJ-123.md
   ```
   | Exit | Meaning | Action |
   |---|---|---|
   | 0 | file written | continue |
   | 4 + "not logged in" | company profile logged out | tell user: run `! env -u CLAUDE_CONFIG_DIR claude` then `/login`; stop |
   | 5 | `JIRA_ERROR` (404, no access) | show the line; stop |
   | 3 / other | timeout or crash | retry once, then show stderr and stop |
4. **Classify** from the first line `JIRA_TYPE: <type>`:
   - `Bug` (or `Defect`) → **bug**
   - `Story`, `Task`, `Subtask`, `Epic`, `New Feature`, `Improvement` → **feature**
   - anything else → **feature**, and say so in the report.
5. **Make the slug:** `<key-lowercase>-<3-6 words from the summary, kebab-case>`.
   For a bug, start the words with `fix-` (e.g. `proj-42-fix-applicant-question-filter`),
   unless the summary already starts with "fix".
   Keep it under ~60 characters.
6. **Pick the suite, then scaffold.** *(skipped under `--intake-only`)* `/eureka:init` is the v1 suite and is **deprecated** — never
   use it. Choose between the two live suites, state which you chose and why, and invoke that
   skill with the Skill tool, following its full flow (gitignore check, branch freshness gate,
   presets table, resolved config). Do not create the folders by hand.

   | The ticket | Suite | Command |
   |---|---|---|
   | Is a **bug** (the classification in step 4) | fix | `/eureka:fix <slug>` — understand, reproduce, plan, fix, verify |
   | The user explicitly asked for prd (said so, or passed `--suite prd`) | prd | `/eureka:prd-init <slug>` |
   | Anything else — one repo, a ticket you already understand | **sdd** (the default) | `/eureka:sdd-init <slug>` |

   Judge repo count from the ticket text, not from its size: a large single-repo refactor is sdd,
   and a two-line change spanning a backend and a frontend is prd. When the ticket does not say,
   choose **sdd** and record the assumption in the report — moving a feature between suites later
   is a re-init, so a wrong guess is cheap only if it is visible.
7. **Fill the inputs** *(skipped under `--intake-only`)***:**
   - Copy the fetched file to `docs/agora/<slug>/inputs/jira-<KEY>.md` (raw record).
   - Append to the suite's own input file, after the template's closing `-->`. **The two suites use
     different files** — `prd-init` never creates `inputs/requirements.md`, so writing there for a
     prd feature leaves the ticket somewhere no stage reads:
     | Suite | File |
     |---|---|
     | sdd | `docs/agora/<slug>/inputs/requirements.md` |
     | prd | `docs/agora/<slug>/inputs/prd_raw.md` |
     ```markdown
     ## Source
     Jira <KEY> (<type>, status <status>), fetched <YYYY-MM-DD> via the company Claude profile.
     Kind: **bug** | **feature**

     ## Raw ask (verbatim from Jira)
     <the fetched Markdown, minus the JIRA_TYPE line>
     ```
   - **Bug only** — append this block, filled from the ticket text. Write
     `not in ticket` for any part the ticket does not state. Do not invent steps.
     ```markdown
     ## Bug framing (for the requirements stage)
     - Current behaviour:
     - Expected behaviour:
     - Steps to reproduce:
     - Where seen (env / role / company):
     - Requirements must include: root cause found in code, the fix, and a regression test
       that fails before the fix.
     ```
   - **Design links** — if the fetched ticket links a claude.ai artifact (`claude.ai/artifact/…` or
     `claude.ai/code/artifact/…`, e.g. wireframes), export it with the `artifact-export` skill to
     `docs/agora/<slug>/inputs/design/artifact` and note the URL and export date in
     `inputs/design/README.md`. Stages and child models cannot open the link itself.
8. **Check for earlier work:** `git log --oneline --all --grep=<KEY> | head` and
   `gh pr list --state all --search <KEY>`. If the ticket status is In Review / Done, or a
   merged PR names the key, say so first in the report: the work may already be done.
9. **Report** to the user: folder path, kind, slug, the branch freshness counts from init,
   anything thin (empty description, no AC, attachments that could not be downloaded,
   Confluence pages linked), and the next command:
   the suite you chose and `/eureka:sdd-requirements <slug>` (sdd) or `/eureka:prd-refine <slug>` (prd).

## Common mistakes

| Mistake | Fix |
|---|---|
| Calling `mcp__claude_ai_Atlassian__*` directly in this session | Those tools are unauthenticated here. Use the script. |
| `CLAUDE_CONFIG_DIR=$HOME/.claude claude …` | Reports "Not logged in". The script uses `env -u CLAUDE_CONFIG_DIR`. |
| Summarising the ticket into requirements.md | Paste it verbatim. The requirements stage does the formalising. |
| Starting the requirements stage automatically | Stop after the report; the user starts the next stage. **Exception:** when `/eureka:orchestrator` called you, return control to it — it drives the stages itself. |
| Treating an empty ticket as fine | Flag "description is empty" in the report. The requirements stage will need the user's input. |

`JIRA_FETCH_MODEL` (default `sonnet`) and `JIRA_FETCH_TIMEOUT` (default 600 s) override the
fetcher.
