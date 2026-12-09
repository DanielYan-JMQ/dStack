#!/usr/bin/env bash
#
# fetch-jira.sh — fetch one Jira issue through the COMPANY Claude profile and print it as Markdown.
#
# The Atlassian connector is logged in only on the company profile (~/.claude). The calling
# session usually runs under CLAUDE_CONFIG_DIR=~/.claude-personal, so we UNSET the variable.
# Setting it to $HOME/.claude instead makes Claude Code report "Not logged in".
#
# Usage: bash fetch-jira.sh <ISSUE-KEY or Jira URL> [output-file]
#   Env: JIRA_FETCH_MODEL (default: sonnet), JIRA_FETCH_TIMEOUT seconds (default: 600)
#
# Only read-only Atlassian tools are allowed. In -p mode every other tool is denied.
set -euo pipefail

ARG="${1:?usage: fetch-jira.sh <ISSUE-KEY|URL> [output-file]}"
OUT="${2:-}"
KEY="$(printf '%s' "$ARG" | grep -oE '[A-Z][A-Z0-9]+-[0-9]+' | head -1 || true)"
[[ -n "$KEY" ]] || { echo "fetch-jira.sh: no issue key found in '$ARG'" >&2; exit 2; }

MODEL="${JIRA_FETCH_MODEL:-sonnet}"
TIMEOUT="${JIRA_FETCH_TIMEOUT:-600}"
P=mcp__claude_ai_Atlassian__
ALLOWED="${P}getJiraIssue,${P}getJiraIssueRemoteIssueLinks,${P}searchJiraIssuesUsingJql,${P}getAccessibleAtlassianResources,${P}getConfluencePage,${P}fetch,${P}search"

PROMPT=$(cat <<PROMPT_EOF
Fetch Jira issue $KEY with the Atlassian MCP tools. You are READ-ONLY: never create, edit,
transition or comment on anything. If the description links Confluence pages, read them too.

Print ONLY the Markdown below, nothing before or after it. Copy text VERBATIM; do not
summarise or rewrite. Write "(none)" for an empty section.

FIRST LINE, exactly: JIRA_TYPE: <issue type name, e.g. Bug, Story, Task, Subtask, Epic>

# $KEY — <summary>

| Field | Value |
|---|---|
| Type | ... |
| Status | ... |
| Priority | ... |
| Reporter | ... |
| Assignee | ... |
| Labels / Components | ... |
| Fix version / Sprint | ... |
| Parent | <key — summary, or (none)> |
| URL | <browse URL> |

## Description
<full description, verbatim, as Markdown>

## Acceptance criteria
<a dedicated AC field if one exists, else (none)>

## Subtasks
<- KEY — summary — status, one per line>

## Linked issues
<- relation KEY — summary — status>

## Comments
<- author, date: full comment text, oldest first>

## Attachments
<- file name — mime type (list only; you cannot download them)>

## Linked Confluence pages
<### title + URL, then the page body verbatim>

If the issue does not exist or you cannot reach Jira, print exactly one line:
JIRA_ERROR: <reason>
PROMPT_EOF
)

TMP="$(mktemp -t jira-fetch.XXXXXX)"
trap 'rm -f "$TMP"' EXIT
# Run from a neutral dir so the repo's CLAUDE.md and settings do not load into the fetcher.
( cd "${TMPDIR:-/tmp}" && printf '%s' "$PROMPT" | env -u CLAUDE_CONFIG_DIR claude -p \
    --model "$MODEL" --allowedTools "$ALLOWED" ) > "$TMP" 2>&1 &
PID=$!
( sleep "$TIMEOUT"; kill "$PID" 2>/dev/null ) 2>/dev/null & WATCH=$!
wait "$PID" || { echo "fetch-jira.sh: claude exited non-zero or timed out after ${TIMEOUT}s" >&2; cat "$TMP" >&2; exit 3; }
kill "$WATCH" 2>/dev/null || true
wait "$WATCH" 2>/dev/null || true

# Drop any warning lines Claude Code prints before the real output.
BODY="$(awk '/^(JIRA_TYPE|JIRA_ERROR):/{f=1} f' "$TMP")"
if [[ -z "$BODY" ]]; then
  grep -q 'Not logged in' "$TMP" && echo "fetch-jira.sh: company profile is not logged in. Run: env -u CLAUDE_CONFIG_DIR claude  then /login" >&2
  echo "fetch-jira.sh: unexpected output:" >&2; cat "$TMP" >&2; exit 4
fi
if [[ "$BODY" == JIRA_ERROR:* ]]; then echo "$BODY" >&2; exit 5; fi

if [[ -n "$OUT" ]]; then printf '%s\n' "$BODY" > "$OUT"; echo "wrote $OUT ($KEY)"; else printf '%s\n' "$BODY"; fi
