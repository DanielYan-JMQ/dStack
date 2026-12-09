#!/usr/bin/env bash
#
# Unit test: bin/publish-sync — the preview/record half of /eureka:prd-publish.
# The MCP calls themselves happen in the skill; this tool decides create / update / unchanged by
# content hash, renders the bodies, and records keys so a re-run never creates a duplicate.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PSY="$HERE/../bin/publish-sync"
FX="$HERE/fixtures/prd/feature"
rc=0
T="$(mktemp -d "${TMPDIR:-/tmp}/agora_pub.XXXXXX")"; trap 'rm -rf "$T"' EXIT
ok()   { echo "  ok: $*"; }
fail() { echo "  FAIL: $*"; rc=1; }
mkdir -p "$T/docs/agora"; cp -R "$FX" "$T/docs/agora/bulk-invite"; F="$T/docs/agora/bulk-invite"
act() { "$PSY" --feature-dir "$F" plan --target "$1" --json | python3 -c "import json,sys;d=json.load(sys.stdin);print(' '.join('%s=%s'%(i['id'],i['action']) for i in d['items']))"; }

# missing config is a gate: stories need jira.project_key (the fixture only sets epic_key)
out="$("$PSY" --feature-dir "$F" plan --target stories 2>&1)"; code=$?
[ $code -eq 3 ] && echo "$out" | grep -q 'jira.project_key' && ok "stories without jira.project_key exits 3 and names the key" || fail "missing config not gated (exit $code): $out"

printf '{"jira":{"project_key":"PROJ"},"confluence":{"space_key":"ENG","parent_page_id":"4242"}}' > "$T/docs/agora/agora.project.json"
a="$(act stories)"
[ "$a" = "S-1=create S-2=create S-3=create" ] && ok "first plan: every story is create" || fail "first plan: $a"
[ -s "$F/outputs/artifacts/publish/stories/S-1.md" ] && ok "renders each body to outputs/artifacts/publish/stories/" || fail "no rendered body"
body="$F/outputs/artifacts/publish/stories/S-1.md"
grep -q 'Given a job I own' "$body" && grep -q 'Covers: PRD-1' "$body" && ok "rendered story has the AC and the PRD reference" || fail "rendered body content wrong"
grep -q '\*\*Jira:\*\*' "$body" && fail "rendered body still carries the local Jira line" || ok "rendered body drops the local Jira line"
j="$("$PSY" --feature-dir "$F" plan --target stories --json)"
echo "$j" | python3 -c '
import json,sys
d=json.load(sys.stdin)
i=d["items"][0]
assert i["title"]=="Recruiter previews a candidate CSV", i["title"]
assert d["target_info"]["epic_key"]=="PROJ-120" and d["target_info"]["project_key"]=="PROJ", d["target_info"]
assert d["summary"]=={"create":3,"update":0,"unchanged":0}, d["summary"]
' 2>/dev/null && ok "--json has title, epic + project key, summary counts" || fail "json plan wrong: $j"

# record S-1..S-3, then nothing to do
for s in 1 2 3; do "$PSY" --feature-dir "$F" record --target stories --id S-$s --key PROJ-12$s --url "https://x.atlassian.net/browse/PROJ-12$s" >/dev/null || fail "record S-$s failed"; done
grep -q '^\*\*Jira:\*\* PROJ-121$' "$F/outputs/stories/S-1.md" && ok "record writes the Jira key back into S-1.md" || fail "Jira key not written back: $(grep Jira "$F/outputs/stories/S-1.md")"
a="$(act stories)"
[ "$a" = "S-1=unchanged S-2=unchanged S-3=unchanged" ] && ok "after record: all unchanged (the written-back key does not change the hash)" || fail "after record: $a"

[ -s "$F/outputs/artifacts/publish/stories/published/S-1.md" ] && ok "record keeps a copy of the published body (for the next preview's diff)" || fail "no published copy"

# edit S-2 -> only S-2 is update, and it carries the existing key
printf -- '- AC-4: Given a send fails, when I retry, then no duplicate invite is created.\n' >> "$F/outputs/stories/S-2.md"
a="$(act stories)"
[ "$a" = "S-1=unchanged S-2=update S-3=unchanged" ] && ok "editing S-2 makes only S-2 an update" || fail "after edit: $a"
k="$("$PSY" --feature-dir "$F" plan --target stories --json | python3 -c "import json,sys;print([i for i in json.load(sys.stdin)['items'] if i['id']=='S-2'][0]['key'])")"
dp="$("$PSY" --feature-dir "$F" plan --target stories --json | python3 -c "import json,sys;print([i for i in json.load(sys.stdin)['items'] if i['id']=='S-2'][0].get('diff_path',''))")"
[ -n "$dp" ] && grep -q '^+- AC-4: Given a send fails' "$F/$dp" && ok "an update item carries a diff of what changed since the last publish" || fail "update diff missing ($dp)"
[ "$k" = "PROJ-122" ] && ok "the update item carries the existing key PROJ-122 (edit, not create)" || fail "update key: $k"

# prd / edd: single Confluence page each
a="$(act prd)"; [ "$a" = "prd=create" ] && ok "prd target is one page (create)" || fail "prd plan: $a"
"$PSY" --feature-dir "$F" record --target prd --id prd --key 99001 --url https://x.atlassian.net/wiki/p/99001 >/dev/null
a="$(act prd)"; [ "$a" = "prd=unchanged" ] && ok "prd unchanged after record" || fail "prd after record: $a"
python3 -c "import json;d=json.load(open('$F/outputs/publish.json'));assert d['prd']['key']=='99001' and d['prd']['url'].endswith('99001')" 2>/dev/null \
  && ok "publish.json stores the page id and url" || fail "publish.json prd entry wrong"
t="$("$PSY" --feature-dir "$F" plan --target edd --json | python3 -c "import json,sys;d=json.load(sys.stdin);print(d['items'][0]['title'], '|', d['target_info']['space_key'], d['target_info']['parent_page_id'])")"
[ "$t" = "EDD — Bulk invite candidates | ENG 4242" ] && ok "edd page title and Confluence target resolved" || fail "edd plan: $t"

# a published PRD url appears in the story body (and changes the hash -> update)
a="$(act stories)"
[ "$a" = "S-1=update S-2=update S-3=update" ] && ok "publishing the PRD makes every story an update (they now link it)" || fail "after prd publish: $a"
grep -q 'wiki/p/99001' "$F/outputs/artifacts/publish/stories/S-1.md" && ok "story bodies link the published PRD page" || fail "PRD link missing from story body"

printf '{broken' > "$F/outputs/publish.json"
"$PSY" --feature-dir "$F" plan --target stories >/dev/null 2>&1; code=$?
[ $code -eq 2 ] && ok "malformed publish.json exits 2 (never silently treated as empty)" || fail "malformed publish.json exit $code"

exit $rc
