---
name: prd-publish
description: Use to publish prd-suite artifacts to Atlassian — the signed-off PRD or EDD as a Confluence page, or the signed-off stories as Jira Stories under the feature's Epic — with a create/update/unchanged preview (content hashes, a diff for every update) and an explicit yes before any write; re-runs update the same issues and pages, never duplicate them. Invoked as /eureka:prd-publish <feature> prd|stories|edd. Triggers on "agora prd publish", "push the stories to jira", "publish the PRD to confluence", "publish the EDD".
---

# prd-publish — Jira stories and Confluence pages

The only prd skill that writes outside this machine. Local files stay the **source of truth**: this
skill pushes copies and never reads anything back from Jira or Confluence. A publish is outward-facing
and hard to undo, so it **always shows a preview and asks first**, and it records every key so the
next run updates instead of duplicating.

## Arguments

`<feature> prd | stories | edd` (one target per run; run it again for another) · `--dry-run` = the
preview only.

## Preconditions

- **Resolve the config** — `resolve-config --feature-dir docs/agora/<feature> --explain`. `suite`
  must be `prd`.
- **Only approved artifacts are published.** `prd` needs `stage` past `refine`; `stories` needs
  `stage` past `stories`; `edd` needs `stage` past `edd` (the stage order is refine → stories → edd →
  plan → implement → verify → done). An artifact that is not signed off is a draft: stop, and say
  which stage must sign it off first.
- **Targets configured.** `publish-sync` names any missing key (exit 3). Ask the user for it and
  write it at the right level: `jira.epic_key` in the feature's `agora.json`; `jira.project_key`,
  `confluence.space_key` and `confluence.parent_page_id` in `docs/agora/agora.project.json` when
  they hold for the whole project.
- **The Atlassian connector is available.** Its tools may be deferred: load them first (ToolSearch
  for the Atlassian tools, e.g. `getAccessibleAtlassianResources`, `createJiraIssue`,
  `editJiraIssue`, `getConfluenceSpaces`, `createConfluencePage`, `updateConfluencePage`). Read each
  tool's schema before calling it — field names differ between sites. If the connector is missing,
  stop and say so; offer the rendered bodies in `outputs/artifacts/publish/<target>/` for a manual
  paste.
- **The Atlassian connector is authenticated only on the company Claude profile** (`~/.claude`).
  Most sessions run under the personal profile (`CLAUDE_CONFIG_DIR=~/.claude-personal`), where the
  Atlassian tools answer "not authenticated". An in-process subagent (the Agent tool) uses the
  session's own credentials, so it cannot fix this. In that case, run steps 4 and 5 (RESOLVE and
  WRITE) in a **headless company-profile child process**, one item per call. The user-level
  `confluence-publish` skill wraps exactly that for Confluence pages, verified 2026-10-29:
  ```
  publish-confluence create --title "<title>" --body <absolute body .md> --space <confluence.space_key> --parent <confluence.parent_page_id>
  publish-confluence update --page <recorded page id> --body <absolute body .md> --message "<what changed>"
  ```
  It prints `PUBLISHED: <id> <url>` or `UPDATED: <id> <url> v<n>` (exit 0), `PUBLISH_ERROR: <reason>`
  (exit 5), or exit 4 when the company profile is logged out. Check first with
  `env -u CLAUDE_CONFIG_DIR claude auth status` (`"loggedIn": true`) and
  `env -u CLAUDE_CONFIG_DIR claude mcp list` (the `claude.ai Atlassian` line says `✔ Connected`).
  For Jira stories, run the same shape by hand:
  ```
  printf '%s' "$PROMPT" | (cd "${TMPDIR:-/tmp}" && env -u CLAUDE_CONFIG_DIR claude -p --model sonnet --output-format text \
    --allowedTools "mcp__claude_ai_Atlassian__getAccessibleAtlassianResources,mcp__claude_ai_Atlassian__searchJiraIssuesUsingJql,mcp__claude_ai_Atlassian__createJiraIssue,mcp__claude_ai_Atlassian__editJiraIssue,Read")
  ```
  `env -u CLAUDE_CONFIG_DIR` is required: setting `CLAUDE_CONFIG_DIR=$HOME/.claude` reports "Not
  logged in". The prompt names the exact action (create or update), the target (space key + parent
  page id, or project + Epic), the title, and the **absolute path** of the rendered body file for
  the child to `Read`, and tells it to pass the content verbatim. The child must print one final
  line `PUBLISHED: <key> <url>` or `PUBLISH_ERROR: <reason>`, and nothing that writes elsewhere.
  The parent session keeps PLAN, PREVIEW, CONFIRM and `publish-sync … record`, so the confirm step
  and the record of keys stay here. A "Not logged in" answer means the company profile is logged
  out: stop and tell the user to run `! env -u CLAUDE_CONFIG_DIR claude` then `/login`.
- **What the connector accepts for a page body** (checked 2026-10-29): `createConfluencePage` and
  `updateConfluencePage` take `contentFormat: html | markdown | adf`. Markdown renders headings,
  pipe tables, lists, code blocks, strikeout and blockquotes, but **no macros** (no info panel, no
  TOC). `html` is plain HTML: a storage-format body with `<ac:structured-macro>` is **rejected**.
  There is no attachment tool. So the rendered body is Markdown with the status line as a first
  blockquote; a page that needs macros or attachments goes through the REST API with an API token
  (see the `confluence-publish` skill). After every write, read the page back and compare heading
  and table counts with the body file; a shortened body means the child summarised: re-run.

## Flow

```
1. PLAN      publish-sync --feature-dir docs/agora/<feature> plan --target <t> --json
             exit 3 → ask for the missing keys (above), write them, run again
             renders every body to outputs/artifacts/publish/<t>/<id>.md and, for an update,
             <id>.diff (what changed since the last publish)
2. PREVIEW   show a table: action · id · title · existing key — and for each update, the diff summary
             (lines added/removed; the diff itself on request). Say where it goes: Jira project + Epic,
             or Confluence space + parent page.
             --dry-run → stop here
3. CONFIRM   AskUserQuestion: publish all (N creates, M updates) / choose items / cancel.
             No yes → nothing is written.
4. RESOLVE   cloudId: jira.cloud_id if set, else getAccessibleAtlassianResources (pick the site whose
             URL the user confirms; offer to store it as jira.cloud_id in agora.project.json).
             Confluence: space id from getConfluenceSpaces for confluence.space_key.
5. WRITE     item by item, in id order. Before each CREATE, look for an existing item first — a run
             can crash between the create call and `record`: a Jira issue under the Epic with the
             same summary (search the Epic's children), or a Confluence page with the same title
             under the parent. Found → ask the user whether to adopt it (`record` its key) instead
             of creating a duplicate. No `confluence.parent_page_id` → say that the page goes to the
             space root and ask before creating it.
             stories/create → createJiraIssue: project = jira.project_key, issue type "Story",
                              summary = the item title, description = the body file (Markdown when the
                              tool accepts it), parent = jira.epic_key
             stories/update → editJiraIssue on the recorded key: summary + description
             prd|edd/create → createConfluencePage under confluence.parent_page_id, title = the item
                              title, body = the body file
             prd|edd/update → updateConfluencePage on the recorded page id (fetch the current version
                              first if the tool needs it)
             after EACH success: publish-sync … record --target <t> --id <id> --key <key> --url <url>
             (for stories this also writes the key into the story file's **Jira:** line)
6. REPORT    the links, and anything that failed
```

## Failure rules

- **Stop at the first failed write.** Items written before it are already recorded, so a re-run
  continues from the rest and never duplicates them. Report the exact error.
- **Epic parent rejected** (some Jira projects link epics with a custom field instead of `parent`):
  do not guess a field. Show the error, create nothing more, and ask the user which field their
  project uses; record the answer in `inputs/stories.md` for the next run.
- **An update whose recorded key no longer exists** (deleted in Jira or Confluence): do not create a
  replacement silently. Ask: recreate (then `record` the new key) or skip.
- Never publish the raw PRD, a draft, history files, or anything outside the target's rendered bodies.

### Next step

After a publish, print what to do next (with the real feature name):
- after `prd` → `/eureka:prd-stories <feature>` (if the stories stage has not run yet);
- after `stories` → `/eureka:prd-edd <feature>`;
- after `edd` → `/eureka:prd-plan <feature>`.
If an approved artifact changes later (through `amend`), running this skill again shows it as an
update with its diff.

## Artifacts

- `outputs/publish.json` — keys, urls and hashes per item (never edit by hand; `publish-sync` owns it).
- `outputs/artifacts/publish/<target>/<id>.md` — the rendered bodies; `published/<id>.md` — what was
  last published; `<id>.diff` — the pending change of an update.
