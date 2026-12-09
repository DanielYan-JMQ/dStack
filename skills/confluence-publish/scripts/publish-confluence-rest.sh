#!/usr/bin/env bash
#
# publish-confluence-rest.sh — create, update, trash or build ONE Confluence page through the
# Confluence REST API with the USER'S OWN API token. The page then shows the user as the only
# author and contributor. (The claude.ai Atlassian connector records "Claude with <user>" as a
# contributor on every page it writes. No prompt or body rule removes that. This script is the
# way around it.)
#
# Usage:
#   publish-confluence-rest.sh build  --body page.md --out page.xhtml            # markdown -> storage format, no network
#   publish-confluence-rest.sh create --title "T" --body page.md [--space KEY] [--parent ID] [--trash-first ID]
#   publish-confluence-rest.sh update --page ID --body page.md [--title "T"] [--message "why"]
#   publish-confluence-rest.sh trash  --page ID
#
# --status-colour 'PREFIX=Colour[=Title]' (repeatable, markdown bodies only): a table cell whose text starts
#   with PREFIX gets a Confluence status lozenge of that Colour (Green, Yellow, Red, Blue, Purple, Grey)
#   titled Title (default PREFIX) in place of the prefix, and a matching cell background.
#
# --body takes Markdown (.md, converted with pandoc) or ready storage format (.xhtml/.html, sent as is).
# --trash-first ID: move that page to the trash BEFORE the create (Confluence refuses a second page
#   with the same title in one space). Trash is reversible from the space's trash.
#
# Credentials, in this order, never printed:
#   CONFLUENCE_TOKEN env, else macOS Keychain item service "confluence-api-token" (-w);
#   CONFLUENCE_EMAIL env, else that Keychain item's account field.
# One-time Keychain setup (run it yourself, it prompts for the token):
#   security add-generic-password -a 'you@company.example' -s confluence-api-token -w
# Token: https://id.atlassian.com/manage-profile/security/api-tokens
#
# Exit codes: 0 ok · 2 usage/validation · 3 pandoc/build · 4 credentials · 5 Confluence error.
set -euo pipefail

SITE="${CONFLUENCE_SITE:-your-site.atlassian.net}"
SPACE="${CONFLUENCE_SPACE:-~71202031ff94a50f32404f9335f999c2afe588}"
PARENT="${CONFLUENCE_PARENT:-571736065}"
BASE="https://$SITE/wiki"
MODE="${1:-}"; shift || true
TITLE=""; BODY=""; PAGE=""; OUT=""; MESSAGE=""; TRASH_FIRST=""; STATUS_COLOURS=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --title) TITLE="$2"; shift 2;; --body) BODY="$2"; shift 2;; --page) PAGE="$2"; shift 2;;
    --space) SPACE="$2"; shift 2;; --parent) PARENT="$2"; shift 2;; --out) OUT="$2"; shift 2;;
    --message) MESSAGE="$2"; shift 2;; --trash-first) TRASH_FIRST="$2"; shift 2;;
    --status-colour) STATUS_COLOURS+="$2"$'\n'; shift 2;;
    *) echo "publish-confluence-rest.sh: unknown option $1" >&2; exit 2;;
  esac
done
case "$MODE" in
  build)  [[ -n "$BODY" && -n "$OUT" ]] || { echo "usage: build --body FILE.md --out FILE.xhtml" >&2; exit 2; };;
  create) [[ -n "$TITLE" && -n "$BODY" ]] || { echo "usage: create --title T --body FILE [--space KEY] [--parent ID] [--trash-first ID]" >&2; exit 2; };;
  update) [[ -n "$PAGE" && -n "$BODY" ]] || { echo "usage: update --page ID --body FILE [--title T] [--message why]" >&2; exit 2; };;
  trash)  [[ -n "$PAGE" ]] || { echo "usage: trash --page ID" >&2; exit 2; };;
  *) echo "usage: publish-confluence-rest.sh build|create|update|trash ..." >&2; exit 2;;
esac

# ---- body: markdown -> storage format ---------------------------------------------------------
build_body() {  # $1 = source file; prints storage-format xhtml on stdout
  local src="$1"
  grep -qiE 'client[_ ]secret|api[_ ]token|password *[:=]' "$src" && { echo "publish-confluence-rest.sh: the body looks like it contains a secret. Refusing." >&2; exit 2; }
  if [[ "${ALLOW_AI_MENTION:-0}" != 1 ]] && grep -qiE 'co-?authored-by|generated with claude|claude code|written by claude|by claude|help of claude|ai-generated|ai generated' "$src"; then
    echo "publish-confluence-rest.sh: the body looks like it carries an AI attribution (rule: none, anywhere). Refusing. ALLOW_AI_MENTION=1 overrides, only for a page about the tooling itself." >&2; exit 2
  fi
  case "$src" in
    *.xhtml|*.html) cat "$src";;
    *)
      command -v pandoc >/dev/null || { echo "publish-confluence-rest.sh: pandoc not found (brew install pandoc)" >&2; exit 3; }
      local tmp; tmp="$(mktemp -t confluence-html.XXXXXX)"
      pandoc "$src" -f markdown+pipe_tables+strikeout+backtick_code_blocks -t html --wrap=none --syntax-highlighting=none -o "$tmp"
      STATUS_COLOURS="$STATUS_COLOURS" python3 -I - "$tmp" <<'PY'
import sys, re, html, os
s = open(sys.argv[1], encoding='utf-8').read()
# status lozenges + cell colours, from --status-colour rules
rules = []
for line in os.environ.get('STATUS_COLOURS', '').splitlines():
    if '=' not in line: continue
    parts = line.split('=')
    rules.append((parts[0], parts[1], parts[2] if len(parts) > 2 else parts[0]))
rules.sort(key=lambda r: -len(r[0]))
BG = {'Green': '#e3fcef', 'Yellow': '#fffae6', 'Red': '#ffebe6', 'Blue': '#deebff', 'Purple': '#eae6ff', 'Grey': '#f4f5f7'}
def td(m):
    attrs, inner = m.group(1), m.group(2)
    for prefix, colour, title in rules:
        if inner.startswith(prefix):
            macro = ('<ac:structured-macro ac:name="status"><ac:parameter ac:name="colour">%s</ac:parameter>'
                     '<ac:parameter ac:name="title">%s</ac:parameter></ac:structured-macro>') % (colour, html.escape(title))
            return '<td%s data-highlight-colour="%s">%s%s</td>' % (attrs, BG.get(colour, '#f4f5f7'), macro, inner[len(prefix):])
    return m.group(0)
if rules:
    s = re.sub(r'<td([^>]*)>(.*?)</td>', td, s, flags=re.S)
# fenced code -> Confluence code macro (CDATA keeps the text verbatim)
def code_macro(m):
    lang = (m.group(1) or '').strip()
    body = html.unescape(m.group(2)).replace(']]>', ']]]]><![CDATA[>')
    param = f'<ac:parameter ac:name="language">{lang}</ac:parameter>' if lang else ''
    return f'<ac:structured-macro ac:name="code">{param}<ac:plain-text-body><![CDATA[{body}]]></ac:plain-text-body></ac:structured-macro>'
s = re.sub(r'<pre[^>]*?(?:class="([^"]*)")?[^>]*><code[^>]*>(.*?)</code></pre>', code_macro, s, flags=re.S)
# storage format is XML: self-close void elements, drop html5 attributes pandoc adds
s = re.sub(r'<(br|hr|img[^>]*?)(?<!/)>', r'<\1 />', s)
s = re.sub(r' id="[^"]*"', '', s)
s = re.sub(r'<colgroup>.*?</colgroup>', '', s, flags=re.S)
s = re.sub(r' style="[^"]*"', '', s)
# named HTML entities -> numeric (XML knows only the five basic ones)
s = re.sub(r'&(?!(amp|lt|gt|quot|apos|#)\w*;)([A-Za-z]\w*);', lambda m: '&#%d;' % ord(html.unescape('&'+m.group(2)+';')) if len(html.unescape('&'+m.group(2)+';'))==1 else m.group(0), s)
sys.stdout.write(s)
PY
      rm -f "$tmp"
      ;;
  esac
}
validate_body() {  # $1 = xhtml file; well-formedness check with the ac:/ri: namespaces declared
  python3 -I - "$1" <<'PY'
import sys, xml.etree.ElementTree as ET
s = open(sys.argv[1], encoding='utf-8').read()
try:
    ET.fromstring('<root xmlns:ac="urn:ac" xmlns:ri="urn:ri">' + s + '</root>')
except ET.ParseError as e:
    print(f'publish-confluence-rest.sh: body is not well-formed XML: {e}', file=sys.stderr); sys.exit(2)
macros = s.count('ac:name="code"')
print(f"BODY_OK: {len(s)} chars, {s.count('<h1')} h1, {s.count('<h2')} h2, {s.count('<table')} tables, {macros} code macros, {s.count('<a ')} links")
PY
}

if [[ "$MODE" == build ]]; then build_body "$BODY" > "$OUT"; validate_body "$OUT"; echo "wrote $OUT"; exit 0; fi

# ---- credentials ------------------------------------------------------------------------------
TOKEN="${CONFLUENCE_TOKEN:-}"; EMAIL="${CONFLUENCE_EMAIL:-}"
if [[ -z "$TOKEN" ]] && command -v security >/dev/null; then TOKEN="$(security find-generic-password -s confluence-api-token -w 2>/dev/null || true)"; fi
if [[ -z "$EMAIL" ]] && command -v security >/dev/null; then EMAIL="$(security find-generic-password -s confluence-api-token 2>/dev/null | sed -n 's/.*"acct"<blob>="\(.*\)"/\1/p' || true)"; fi
[[ -n "$TOKEN" && -n "$EMAIL" ]] || { echo "publish-confluence-rest.sh: no credentials. Set CONFLUENCE_EMAIL and CONFLUENCE_TOKEN, or store them once: security add-generic-password -a 'you@company.example' -s confluence-api-token -w" >&2; exit 4; }
NETRC="$(mktemp -t confluence-netrc.XXXXXX)"; trap 'rm -f "$NETRC"' EXIT
printf 'machine %s login %s password %s\n' "$SITE" "$EMAIL" "$TOKEN" > "$NETRC"   # keeps the token off the process list
api() { curl -sS --netrc-file "$NETRC" -H "Accept: application/json" "$@"; }   # never echo its input
jget() { python3 -I -c 'import sys,json
d=json.load(sys.stdin); 
for k in sys.argv[1].split("."):
    d = d[int(k)] if k.isdigit() else d.get(k, "") if isinstance(d, dict) else ""
print(d if d is not None else "")' "$1"; }

trash_page() {
  local id="$1" code
  code=$(api -o /dev/null -w '%{http_code}' -X DELETE "$BASE/api/v2/pages/$id")
  [[ "$code" == 204 ]] || { echo "publish-confluence-rest.sh: trash of page $id failed (HTTP $code)" >&2; exit 5; }
  echo "TRASHED: $id (restore from the space trash if needed)"
}

if [[ "$MODE" == trash ]]; then trash_page "$PAGE"; exit 0; fi

TMPB="$(mktemp -t confluence-body.XXXXXX)"; trap 'rm -f "$NETRC" "$TMPB"' EXIT
build_body "$BODY" > "$TMPB"; validate_body "$TMPB"

if [[ "$MODE" == create ]]; then
  SPACE_ID=$(api "$BASE/api/v2/spaces?keys=$SPACE&limit=1" | jget results.0.id)
  [[ -n "$SPACE_ID" ]] || { echo "publish-confluence-rest.sh: space $SPACE not found (wrong key, or the token has no access)" >&2; exit 5; }
  [[ -n "$TRASH_FIRST" ]] && trash_page "$TRASH_FIRST"
  PAYLOAD=$(SPACE_ID="$SPACE_ID" PARENT="$PARENT" TITLE="$TITLE" python3 -I - "$TMPB" <<'PY'
import json, os, sys
d = {"spaceId": os.environ["SPACE_ID"], "status": "current", "title": os.environ["TITLE"],
     "body": {"representation": "storage", "value": open(sys.argv[1], encoding="utf-8").read()}}
if os.environ.get("PARENT"): d["parentId"] = os.environ["PARENT"]
print(json.dumps(d))
PY
)
  RESP=$(api -H "Content-Type: application/json" -d "$PAYLOAD" "$BASE/api/v2/pages")
  ID=$(printf '%s' "$RESP" | jget id); [[ -n "$ID" ]] || { echo "publish-confluence-rest.sh: create failed:" >&2; printf '%s\n' "$RESP" | cut -c1-600 >&2; exit 5; }
  echo "PUBLISHED: $ID $BASE$(printf '%s' "$RESP" | jget _links.webui)"
else
  CUR=$(api "$BASE/api/v2/pages/$PAGE")
  VER=$(printf '%s' "$CUR" | jget version.number); CURTITLE=$(printf '%s' "$CUR" | jget title)
  [[ -n "$VER" ]] || { echo "publish-confluence-rest.sh: page $PAGE not found" >&2; exit 5; }
  PAYLOAD=$(PAGE="$PAGE" TITLE="${TITLE:-$CURTITLE}" VER="$VER" MESSAGE="${MESSAGE:-Content update}" python3 -I - "$TMPB" <<'PY'
import json, os, sys
print(json.dumps({"id": os.environ["PAGE"], "status": "current", "title": os.environ["TITLE"],
  "body": {"representation": "storage", "value": open(sys.argv[1], encoding="utf-8").read()},
  "version": {"number": int(os.environ["VER"]) + 1, "message": os.environ["MESSAGE"]}}))
PY
)
  RESP=$(api -H "Content-Type: application/json" -X PUT -d "$PAYLOAD" "$BASE/api/v2/pages/$PAGE")
  NEWVER=$(printf '%s' "$RESP" | jget version.number); [[ -n "$NEWVER" ]] || { echo "publish-confluence-rest.sh: update failed:" >&2; printf '%s\n' "$RESP" | cut -c1-600 >&2; exit 5; }
  echo "UPDATED: $PAGE $BASE$(printf '%s' "$RESP" | jget _links.webui) v$NEWVER"
fi
