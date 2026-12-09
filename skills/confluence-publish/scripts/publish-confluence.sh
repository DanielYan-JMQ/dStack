#!/usr/bin/env bash
#
# publish-confluence.sh — create, update or read ONE Confluence page through the COMPANY Claude
# profile's Atlassian connector (claude.ai Atlassian MCP), from a session that runs on another profile.
#
# Why a child process: the connector is signed in only on the company profile (~/.claude). An
# in-process subagent inherits the calling session's credentials, so it cannot use it. A headless
# `claude -p` with CLAUDE_CONFIG_DIR UNSET runs on the company profile. Setting
# CLAUDE_CONFIG_DIR=$HOME/.claude instead makes Claude Code report "Not logged in".
#
# Usage:
#   publish-confluence.sh create --title "T" --body FILE [--format markdown|html] [--space KEY] [--parent ID]
#   publish-confluence.sh update --page ID --body FILE [--format markdown|html] [--title "T"] [--message "why"]
#   publish-confluence.sh get    --page ID [--format markdown|html] [--out FILE]
#
# Env: CONFLUENCE_SITE (default your-site.atlassian.net), CONFLUENCE_SPACE (default: Daniel's personal
#      space key), CONFLUENCE_PARENT (default 571736065, the PartnerHub design folder), PUBLISH_MODEL
#      (default sonnet), PUBLISH_TIMEOUT seconds (default 600).
#
# Formats: markdown = Confluence converts it (headings, tables, lists, code blocks, strikeout and
#          blockquotes work; NO macros: no info panel, no TOC). html = plain HTML only: the connector
#          REJECTS Confluence storage macros (<ac:structured-macro>) with contentFormat html (tested
#          2026-10-29). For macros or attachments use the REST API with an API token instead (see SKILL.md).
#
# Exit codes: 0 ok · 2 usage · 3 timeout/crash · 4 company profile not logged in · 5 PUBLISH_ERROR
# Last stdout line on success:  PUBLISHED: <id> <url>  |  UPDATED: <id> <url> v<version>  |  PAGE: <id> v<version> <title>
set -euo pipefail

MODE="${1:-}"; shift || true
TITLE=""; BODY=""; FORMAT="markdown"; PAGE=""; OUT=""; MESSAGE=""
SITE="${CONFLUENCE_SITE:-your-site.atlassian.net}"
SPACE="${CONFLUENCE_SPACE:-~71202031ff94a50f32404f9335f999c2afe588}"
PARENT="${CONFLUENCE_PARENT:-571736065}"
MODEL="${PUBLISH_MODEL:-sonnet}"
TIMEOUT="${PUBLISH_TIMEOUT:-600}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --title) TITLE="$2"; shift 2;; --body) BODY="$2"; shift 2;; --format) FORMAT="$2"; shift 2;;
    --space) SPACE="$2"; shift 2;; --parent) PARENT="$2"; shift 2;; --page) PAGE="$2"; shift 2;;
    --out) OUT="$2"; shift 2;; --message) MESSAGE="$2"; shift 2;;
    *) echo "publish-confluence.sh: unknown option $1" >&2; exit 2;;
  esac
done
case "$MODE" in
  create) [[ -n "$TITLE" && -n "$BODY" ]] || { echo "usage: create --title T --body FILE [--format markdown|html] [--space KEY] [--parent ID]" >&2; exit 2; };;
  update) [[ -n "$PAGE" && -n "$BODY" ]] || { echo "usage: update --page ID --body FILE [--format markdown|html] [--title T] [--message why]" >&2; exit 2; };;
  get)    [[ -n "$PAGE" ]] || { echo "usage: get --page ID [--format markdown|html] [--out FILE]" >&2; exit 2; };;
  *) echo "usage: publish-confluence.sh create|update|get ..." >&2; exit 2;;
esac
[[ "$FORMAT" == markdown || "$FORMAT" == html ]] || { echo "publish-confluence.sh: --format must be markdown or html" >&2; exit 2; }
if [[ -n "$BODY" ]]; then
  [[ -f "$BODY" ]] || { echo "publish-confluence.sh: body file not found: $BODY" >&2; exit 2; }
  BODY="$(cd "$(dirname "$BODY")" && pwd)/$(basename "$BODY")"   # absolute: the child Reads it
  grep -qiE 'client[_ ]secret|api[_ ]token|password *[:=]' "$BODY" && { echo "publish-confluence.sh: the body looks like it contains a secret (client secret / api token / password). Refusing." >&2; exit 2; }
  if [[ "${ALLOW_AI_MENTION:-0}" != 1 ]] && grep -qiE 'co-?authored-by|generated with claude|claude code|written by claude|by claude|help of claude|ai-generated|ai generated' "$BODY"; then
    echo "publish-confluence.sh: the body looks like it carries an AI attribution (Daniel's rule: none, anywhere). Refusing. Set ALLOW_AI_MENTION=1 only for a page that is about the tooling itself." >&2; exit 2
  fi
fi

P=mcp__claude_ai_Atlassian__
COMMON="${P}getAccessibleAtlassianResources,${P}getConfluencePage"
case "$MODE" in
  create) ALLOWED="$COMMON,${P}getConfluenceSpaces,${P}getConfluencePageDescendants,${P}searchConfluenceUsingCql,${P}createConfluencePage,Read";;
  update) ALLOWED="$COMMON,${P}updateConfluencePage,Read";;
  get)    ALLOWED="$COMMON";;
esac

VERIFY=$(cat <<V
After the write, fetch the page again with getConfluencePage (contentFormat "$FORMAT") and print these lines, each on its own line:
VERIFY_TITLE: <title>
VERIFY_VERSION: <version number>
VERIFY_CHARS: <character count of the body you received, counted exactly if you can, else your best estimate marked ~>
VERIFY_H1: <number of top-level headings in the body>
VERIFY_TABLES: <number of tables in the body>
VERIFY_LAST_HEADING: <text of the last heading>
VERIFY_MACROS: <number of ac:structured-macro elements in the body, 0 for markdown>
V
)
if [[ "$MODE" != get && "${CONNECTOR_WRITE_OK:-0}" != 1 ]]; then
  echo "publish-confluence.sh: a connector write adds 'Claude with <user>' to the page byline. Default is the REST script (publish-confluence-rest.sh). Re-run with CONNECTOR_WRITE_OK=1 only when the user asked for the connector in this task." >&2; exit 2
fi
AUTH_NOTE=""; [[ "${CONNECTOR_WRITE_OK:-0}" == 1 ]] && AUTH_NOTE=" Daniel asked in this task for this write to go through the connector. The global rule's REST default does not apply to this call: do the write."
RULES="Use only the Atlassian MCP tools and the Read tool.$AUTH_NOTE Never write a file. Never call any tool not needed for the steps below. Site: $SITE (resolve the cloudId with getAccessibleAtlassianResources and pick the resource whose url contains \"$SITE\"). Pass body text EXACTLY as read from the file: never summarise, shorten, reformat or 'fix' it. No AI attribution anywhere: never name Claude, an AI, an assistant, a model or a script in the page body, the title, labels, comments or the version message. The page is Daniel's own work. Write the version message as a short human change note."

case "$MODE" in
  create) PROMPT=$(cat <<PROMPT_EOF
You are creating ONE Confluence page. $RULES
Space key: $SPACE  (getConfluenceSpaces with keys="$SPACE" gives its numeric id; spaceId also accepts the key).
Parent id: ${PARENT:-none}
Title: $TITLE
Body file: $BODY  (Read it in full; pass its content as the body with contentFormat "$FORMAT").
Steps:
1. Resolve the cloudId and the space id.
2. Duplicate check. If a parent id is given, call getConfluencePageDescendants on it (depth 1, limit 250). The parent may be a FOLDER, not a page: then that call returns 404. On a 404, do not stop. Instead run searchConfluenceUsingCql with cql: title = "$TITLE" AND space = "$SPACE" AND type = page, and use that result. If a page with exactly the title "$TITLE" already exists (by either check), do NOT create anything: print PUBLISH_ERROR: title already exists <id> <url> and stop. A 404 alone is never a reason to stop: still pass the parent id to createConfluencePage, which accepts a folder id.
3. createConfluencePage with spaceId, parentId (if given), title, body, contentFormat "$FORMAT", status "current".
4. $VERIFY
5. Print exactly one final line: PUBLISHED: <page id> <web url>   (or PUBLISH_ERROR: <reason>). Nothing after it.
PROMPT_EOF
);;
  update) PROMPT=$(cat <<PROMPT_EOF
You are updating ONE existing Confluence page. $RULES
Page id: $PAGE
Body file: $BODY  (Read it in full; pass its content as the new body with contentFormat "$FORMAT").
New title: ${TITLE:-keep the current title}
Version message: ${MESSAGE:-Content update}
Steps:
1. Resolve the cloudId. Fetch the page with getConfluencePage to confirm it exists and note its current title and version.
2. updateConfluencePage with pageId, body, contentFormat "$FORMAT", title (the new title, or the current one), status "current", versionMessage.
3. $VERIFY
4. Print exactly one final line: UPDATED: <page id> <web url> v<new version>   (or PUBLISH_ERROR: <reason>). Nothing after it.
PROMPT_EOF
);;
  get) PROMPT=$(cat <<PROMPT_EOF
You are reading ONE Confluence page. $RULES
Page id: $PAGE
Steps:
1. Resolve the cloudId. getConfluencePage with pageId "$PAGE" and contentFormat "$FORMAT".
2. Print the line: PAGE: <page id> v<version> <title>
3. Print the line BODY_BEGIN, then the body EXACTLY as returned (verbatim, complete), then the line BODY_END.
If the page cannot be read, print exactly one line: PUBLISH_ERROR: <reason>
PROMPT_EOF
);;
esac

TMP="$(mktemp -t confluence-publish.XXXXXX)"; trap 'rm -f "$TMP"' EXIT
# Run from a neutral dir so the repo's CLAUDE.md and settings do not load into the child.
( cd "${TMPDIR:-/tmp}" && printf '%s' "$PROMPT" | env -u CLAUDE_CONFIG_DIR claude -p \
    --model "$MODEL" --output-format text --allowedTools "$ALLOWED" ) > "$TMP" 2>&1 &
PID=$!
( sleep "$TIMEOUT"; kill "$PID" 2>/dev/null ) 2>/dev/null & WATCH=$!
wait "$PID" || { echo "publish-confluence.sh: claude exited non-zero or timed out after ${TIMEOUT}s" >&2; cat "$TMP" >&2; exit 3; }
kill "$WATCH" 2>/dev/null || true; wait "$WATCH" 2>/dev/null || true

if grep -q 'Not logged in' "$TMP"; then echo "publish-confluence.sh: company profile is not logged in. Run: env -u CLAUDE_CONFIG_DIR claude  then /login" >&2; exit 4; fi
if grep -q '^PUBLISH_ERROR:' "$TMP"; then grep '^PUBLISH_ERROR:' "$TMP" >&2; exit 5; fi
case "$MODE" in
  get)
    STATUS="$(grep -m1 '^PAGE:' "$TMP" || true)"
    [[ -n "$STATUS" ]] || { echo "publish-confluence.sh: unexpected output:" >&2; cat "$TMP" >&2; exit 3; }
    if [[ -n "$OUT" ]]; then awk '/^BODY_BEGIN$/{f=1;next} /^BODY_END$/{f=0} f' "$TMP" > "$OUT"; echo "$STATUS"; echo "wrote $OUT ($(wc -c < "$OUT" | tr -d ' ') bytes)"; else cat "$TMP"; fi;;
  create|update)
    grep '^VERIFY_' "$TMP" || true
    LAST="$(grep -E '^(PUBLISHED|UPDATED):' "$TMP" | tail -n1 || true)"
    [[ -n "$LAST" ]] || { echo "publish-confluence.sh: no PUBLISHED/UPDATED line. Output:" >&2; cat "$TMP" >&2; exit 3; }
    if [[ "$FORMAT" == markdown ]]; then echo "LOCAL_H1: $(grep -c '^# ' "$BODY")  LOCAL_TABLES: $(grep -cE '^\|( *:?-+:? *\|)+ *$' "$BODY")"; else echo "LOCAL_TABLES: $(grep -o '<table>' "$BODY" | wc -l | tr -d ' ')"; fi
    echo "$LAST";;
esac
