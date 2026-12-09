---
name: confluence-publish
description: Use when the user asks to publish, post, or update a document on Confluence (your-site.atlassian.net) from this session — "publish this to Confluence", "put the design on Confluence", "update the Confluence page". Runs the write through the company Claude profile's Atlassian connector in a headless child process, because that connector is not signed in on the personal profile.
---

# confluence-publish — one page to Confluence through the company profile

## The problem it solves

The Atlassian connector ("claude.ai Atlassian", `mcp__claude_ai_Atlassian__*`) is signed in only on the
**company** Claude profile (`~/.claude`). Most sessions run on the personal profile
(`CLAUDE_CONFIG_DIR=~/.claude-personal`), where those tools answer "not authenticated". The
"claude.ai Atlassian Rovo" connector on the personal profile needs an OAuth sign-in through `/mcp`
that only the user can do. An in-process subagent (the Agent tool) inherits the session's
credentials, so it cannot help either.

What works: a **headless `claude -p` child process with `CLAUDE_CONFIG_DIR` unset**, which runs on
the company profile and has the connector. `scripts/publish-confluence.sh` wraps that call for
one page: create, update, or read. Verified on 2026-10-29 (a test page, "Design: PartnerHub ATS
Permissions API (ECM-8718)").

## Which path: REST for every write, the connector for reads only

**The connector attributes to Claude.** Every page created or edited through the claude.ai Atlassian
connector shows "Claude with daniel.y" under Contributors in the page byline (seen 2026-11-23, page
<page id>). That is metadata Atlassian sets for its MCP server. The body rule below cannot remove it.
Daniel's rule is no AI attribution anywhere, so:

| Need | Use |
|---|---|
| create / update / trash a page | `scripts/publish-confluence-rest.sh` — REST API v2 with Daniel's own API token. The page shows him alone |
| read a page | either script's `get`; the connector is fine for reads |

`publish-confluence-rest.sh build|create|update|trash`: Markdown in (pandoc → storage format, fenced
code → code macro, validated as XML before sending), or a ready `.xhtml`. Credentials: `CONFLUENCE_TOKEN`
and `CONFLUENCE_EMAIL` from the environment, else the macOS Keychain item `confluence-api-token`
(one-time: `security add-generic-password -a 'you@company.example' -s confluence-api-token -w`, run
by Daniel, it prompts for the token). The token goes to curl through a temp netrc file and is never
printed. `create --trash-first <id>` moves a connector-made page to the trash first, since one space
refuses two pages with one title.

The connector script `publish-confluence.sh` stays for `get`, and for a write only when the user asks
for the connector in the current task: run it with `CONNECTOR_WRITE_OK=1`, which also tells the child
that the user asked, since the child loads the same global rule and otherwise refuses.

## Before publishing

1. **The company profile must be signed in and the connector connected.**
   ```
   env -u CLAUDE_CONFIG_DIR claude auth status      # "loggedIn": true
   env -u CLAUDE_CONFIG_DIR claude mcp list         # claude.ai Atlassian: ... ✔ Connected
   ```
   "Not logged in" → tell the user: `! env -u CLAUDE_CONFIG_DIR claude` then `/login`. Stop.
   `! Needs authentication` on the Atlassian line → the user re-authorizes it in that profile. Stop.
2. **Write the page as a local Markdown file first** and show the user where it is. Local files stay
   the source of truth; Confluence holds a copy.
3. **No secrets in the body.** Partner PDFs often carry sandbox client ids and secrets. Leave them
   out and say where they live. The script refuses a body that looks like it holds a secret.
4. **Ask before the first create** (space, parent, title). A publish is outward-facing. An update to a
   page this session created needs no second question.
5. **No AI attribution, anywhere on the page.** Nothing in the body, the title, labels, comments or the
   version message may name Claude, an AI, an assistant, a model or a script. The page reads as the
   user's own work. The script refuses a body with attribution phrases (`ALLOW_AI_MENTION=1` overrides,
   only for a page that is about the tooling itself). The default version message is `Content update`;
   pass `--message` with a short human change note instead.

## Usage

```
publish-confluence create --title "T" --body page.md [--format markdown|html] [--space KEY] [--parent ID]
publish-confluence update --page ID --body page.md [--format markdown|html] [--title "T"] [--message "why"]
publish-confluence get    --page ID [--format markdown|html] [--out readback.md]
```

Defaults: site `your-site.atlassian.net`; space = Daniel's personal space
(`~71202031ff94a50f32404f9335f999c2afe588`); parent `571736065` (the folder that holds the PartnerHub
design pages). Override with `--space`, `--parent`, or `CONFLUENCE_SITE` / `CONFLUENCE_SPACE` /
`CONFLUENCE_PARENT`. `PUBLISH_MODEL` (default `sonnet`) and `PUBLISH_TIMEOUT` (default 600 s)
tune the child. A 40 KB page takes about one to two minutes per call.

What the child does, per mode:

| Mode | Tools it may use | Steps |
|---|---|---|
| `create` | getAccessibleAtlassianResources, getConfluenceSpaces, getConfluencePageDescendants, createConfluencePage, getConfluencePage, Read | resolve cloudId and space id → check the parent's children for the same title (no duplicate) → create → read back and report counts |
| `update` | getAccessibleAtlassianResources, getConfluencePage, updateConfluencePage, Read | confirm the page exists → update with a version message → read back and report counts |
| `get` | getAccessibleAtlassianResources, getConfluencePage | fetch; with `--out` the body is saved to a file |

Last stdout line: `PUBLISHED: <id> <url>` · `UPDATED: <id> <url> v<n>` · `PAGE: <id> v<n> <title>`.
Before it, `VERIFY_*` lines (title, version, chars, H1 count, table count, last heading) from the
read-back, and `LOCAL_*` counts from the body file so you can compare. Exit codes: 0 ok · 2 usage ·
3 timeout or crash · 4 company profile not logged in · 5 `PUBLISH_ERROR: <reason>` (printed on stderr).

## Formats: what the connector accepts

`createConfluencePage` and `updateConfluencePage` take `contentFormat: html | markdown | adf`.

| Format | Works | Does not work |
|---|---|---|
| `markdown` (default) | headings, pipe tables, lists, code blocks, `~~strikeout~~`, blockquotes, links | Confluence macros: no info/warning panel, no table of contents |
| `html` | plain HTML | **storage-format macros**: a body with `<ac:structured-macro>` is rejected (tested 2026-10-29) |

So for a normal document use Markdown and put the status line (status, author, date, source) as a
first-line blockquote. If the page needs macros (panels, TOC, code macro) or **attachments** (the
connector has no upload tool), use the Confluence REST API with an API token instead; the pattern
is `my_app/Integrations/PartnerHub/confluence-publish/publish.sh` in the Obsidian vault (storage
format body, `POST /wiki/api/v2/pages`, attachments through `rest/api/content/{id}/child/attachment`).
Run it with `! CONFLUENCE_EMAIL=... CONFLUENCE_TOKEN=... bash publish.sh` so the token never passes
through the model.

## After publishing

- Compare `VERIFY_H1` / `VERIFY_TABLES` with `LOCAL_H1` / `LOCAL_TABLES`. A mismatch means the child
  shortened the body: re-run the update.
- The read-back tool returns no parent field and sometimes no version, so the script cannot prove
  the parent placement. Ask the user to check the breadcrumb once. Chrome automation does not help:
  Confluence asks for a login there, and you never enter credentials.
- Record the page id and URL next to the source file (a `PUBLISHED.md`), so the next run updates
  instead of creating a duplicate.
- For prd-suite artifacts use `/eureka:prd-publish`, which adds the preview, the confirm step and the
  `publish-sync` record; its WRITE step can call this script.

## Do not

| Do not | Why |
|---|---|
| Call `mcp__claude_ai_Atlassian__*` directly in a personal-profile session | Not authenticated there |
| Set `CLAUDE_CONFIG_DIR=$HOME/.claude` for the child | Reports "Not logged in". Unset the variable instead |
| Dispatch an Agent-tool subagent to do the write | It inherits the session's credentials, same problem |
| Paste the page body into the prompt | The child Reads the file; the prompt names the absolute path |
| Send `<ac:structured-macro>` through the connector | Rejected; use Markdown or the REST script |
| Let the child summarise | The prompt says verbatim; the VERIFY counts catch a shortened body |
| Put an AI or tool attribution anywhere on the page | Daniel's rule (global CLAUDE.md): pages read as his work. Body, title, labels, comments and version message |
