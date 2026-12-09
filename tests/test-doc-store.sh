#!/usr/bin/env bash
# Offline tests for bin/doc-store (the file side of /eureka:doc-compose), in a throwaway folder.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DS="$HERE/../bin/doc-store"
fail=0
ok()  { echo "  ok: $1"; }
bad() { echo "  FAIL: $1"; fail=1; }
T="$(mktemp -d "${TMPDIR:-/tmp}/doc-store-test.XXXXXX")" || { echo "  FAIL: mktemp failed"; exit 1; }
[ -n "$T" ] && [ -d "$T" ] || { echo "  FAIL: no temp folder"; exit 1; }
T="$(cd -- "$T" && pwd -P)" || exit 1
case "$(basename -- "$T")" in doc-store-test.*) ;; *) echo "  FAIL: unexpected temp path $T"; exit 1;; esac
trap 'case "$(basename -- "$T")" in doc-store-test.*) rm -rf -- "$T";; esac' EXIT
export EUREKA_DOC_STATE="$T/state.json" EUREKA_DOC_VAULT="$T/vault"
mkdir -p "$T/vault/PartnerHub"
j() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }

echo "== doc-store =="

out="$("$DS" config)"
[ "$(echo "$out" | j 'd["vault"]')" = "$T/vault" ] && ok "config reads EUREKA_DOC_VAULT" || bad "config vault: $out"
echo "$out" | j '" ".join(d["types"])' | grep -q "guide" && ok "config lists the standards' types" || bad "types missing guide"

"$DS" remember --type guide --destination "$T/vault/PartnerHub" >/dev/null
[ "$("$DS" config | j 'd["last"]["type"]')" = "guide" ] && ok "remember stores the last type" || bad "remember"

out="$("$DS" prepare --dest "$T/vault/PartnerHub" --title "PartnerHub SSO Guide" --dry-run)"
[ "$(echo "$out" | j 'd["action"]')" = "new" ] && [ ! -e "$T/vault/PartnerHub/PartnerHub SSO Guide" ] \
  && ok "prepare --dry-run reports new and creates nothing" || bad "dry-run: $out"

out="$("$DS" prepare --dest "$T/vault/PartnerHub" --title "PartnerHub SSO Guide")"
D="$T/vault/PartnerHub/PartnerHub SSO Guide"
[ -d "$D" ] && [ ! -e "$D/assets" ] && [ "$(echo "$out" | j 'd["action"]')" = "new" ] && ok "prepare makes the doc folder (assets/ waits for the first write)" || bad "new: $out"

echo "first text" > "$D/PartnerHub SSO Guide.md"
out="$("$DS" prepare --dest "$T/vault/PartnerHub" --title "PartnerHub SSO Guide")"
arch="$(echo "$out" | j 'd["archived"]')"
[ "$(echo "$out" | j 'd["action"]')" = "update" ] && [ "$(cat "$arch")" = "first text" ] \
  && ok "update copies the old text to _versions first" || bad "update: $out"
out="$("$DS" prepare --dest "$T/vault/PartnerHub" --title "PartnerHub SSO Guide")"
[ "$(ls "$D/_versions" | wc -l | tr -d ' ')" = "2" ] && ok "a second update in the same minute keeps both copies" || bad "versions: $(ls "$D/_versions")"

echo "loose text" > "$T/vault/PartnerHub/Old Note.md"
out="$("$DS" prepare --dest "$T/vault/PartnerHub" --title "Old Note")"
[ "$(echo "$out" | j 'd["action"]')" = "convert" ] && [ "$(cat "$T/vault/PartnerHub/Old Note/Old Note.md")" = "loose text" ] \
  && [ "$(cat "$(echo "$out" | j 'd["archived"]')")" = "loose text" ] && [ ! -e "$T/vault/PartnerHub/Old Note.md" ] \
  && ok "a loose file is converted to the folder layout, with a copy in _versions" || bad "convert: $out"

out="$("$DS" prepare --dest "$T/vault/PartnerHub" --title "a/b: c")"
echo "$out" | j 'd["doc_dir"]' | grep -q "a-b- c$" && ok "characters a file name cannot hold are replaced" || bad "clean title: $out"

out="$("$DS" similar --dest "$T/vault" --title "PartnerHub Embedded SSO guide")"
echo "$out" | j 'd["similar"][0]["path"]' | grep -q "PartnerHub SSO Guide" && ok "similar finds a doc sharing title words" || bad "similar: $out"
echo "$out" | grep -q "_versions" && bad "similar must skip _versions" || ok "similar skips _versions copies"

echo '{"published": [{"target": "confluence", "url": "u"}]}' > "$D/meta.json"
"$DS" meta --doc-dir "$D" --type guide --source '{"key":"S1","kind":"code"}' --set 'how_sure=[{"part":"a","level":"High"}]' --set topic_status=Built >/dev/null
m="$D/meta.json"
[ "$(j 'd["published"][0]["url"]' < "$m")" = "u" ] && [ "$(j 'd["sources"][0]["key"]' < "$m")" = "S1" ] \
  && [ "$(j 'd["how_sure"][0]["level"]' < "$m")" = "High" ] && [ "$(j 'd["topic_status"]' < "$m")" = "Built" ] \
  && ok "meta writes fields and keeps published" || bad "meta: $(cat "$m")"

"$DS" prepare --dest "$T/nope" --title x >/dev/null 2>&1; [ $? -eq 1 ] && ok "a missing destination exits 1" || bad "missing dest exit code"

cat > "$T/chat.jsonl" <<'JL'
{"type":"user","timestamp":"2026-12-04T01:19:00Z","message":{"content":"yes, build doc-compose after the reviews"}}
{"type":"user","timestamp":"2026-12-04T01:20:00Z","message":{"content":[{"type":"tool_result","content":"x"}]}}
{"type":"user","timestamp":"2026-12-04T01:21:00Z","message":{"content":"<system-reminder>noise</system-reminder>go with A"}}
{"type":"assistant","timestamp":"2026-12-04T01:22:00Z","message":{"content":"ok"}}
JL
out="$(TZ=UTC "$DS" chat turns --transcript "$T/chat.jsonl")"
[ "$(echo "$out" | j 'len(d["turns"])')" = "2" ] && echo "$out" | j 'd["turns"][1]["text"]' | grep -qx "go with A" \
  && ok "chat turns keeps user text, drops tool results and reminders" || bad "chat turns: $out"
out="$(TZ=UTC "$DS" chat turns --transcript "$T/chat.jsonl" --grep "doc-compose")"
echo "$out" | j 'd["turns"][0]["at"]' | grep -q "2026-12-04 01:19" && ok "chat turns --grep gives the local time locator" || bad "chat grep: $out"

out="$(TZ=UTC "$DS" chat turns --transcript "$T/chat.jsonl" --role all)"
[ "$(echo "$out" | j 'len(d["turns"])')" = "3" ] && echo "$out" | j 'd["turns"][2]["role"]' | grep -qx agent \
  && ok "chat turns --role all adds the agent's text" || bad "role all: $out"
cat > "$T/tools.jsonl" <<'JL'
{"type":"assistant","timestamp":"2026-12-04T02:00:00Z","message":{"content":[{"type":"tool_use","name":"Skill","input":{"skill":"eureka:fix"}},{"type":"tool_use","name":"Bash","input":{"command":"timeout 5 ls"}}]}}
{"type":"user","timestamp":"2026-12-04T02:00:05Z","message":{"content":[{"type":"tool_result","is_error":true,"content":"timeout: command not found"}]}}
{"type":"user","timestamp":"2026-12-04T02:00:06Z","message":{"content":[{"type":"tool_result","content":"fine"}]}}
JL
out="$(TZ=UTC "$DS" chat turns --transcript "$T/tools.jsonl" --tools)"
[ "$(echo "$out" | j 'len(d["turns"])')" = "3" ] && echo "$out" | j 'd["turns"][0]["text"]' | grep -qx "Skill eureka:fix" \
  && echo "$out" | j 'd["turns"][2]["text"]' | grep -q "^ERROR timeout: command not found" \
  && ok "chat turns --tools lists tool calls and failed results only" || bad "tools: $out"
printf '%s\n' '{"type":"user","timestamp":"2026-12-04T03:00:00Z","message":{"content":"<command-message>eureka:fix</command-message>\n<command-name>/eureka:fix</command-name>\n<command-args>PROJ-588 uploads fail</command-args>"}}' > "$T/slash.jsonl"
TZ=UTC "$DS" chat turns --transcript "$T/slash.jsonl" | j 'd["turns"][0]["text"]' | grep -qx "/eureka:fix PROJ-588 uploads fail" \
  && ok "a typed slash command is kept as the user's turn with its arguments" || bad "slash turn dropped"
[ "$(TZ=UTC "$DS" chat turns --transcript "$T/tools.jsonl" | j 'len(d["turns"])')" = "0" ] \
  && ok "without --tools, tool calls stay out" || bad "tools leak without the flag"
out="$(TZ=UTC "$DS" chat turns --transcript "$T/chat.jsonl" --since 01:20 --until 01:21)"
[ "$(echo "$out" | j 'len(d["turns"])')" = "1" ] && ok "chat turns --since/--until keep a time window" || bad "window: $out"

mkdir -p "$D/_reviews/20260101-000000"; echo "VERDICT: PASS" > "$D/_reviews/20260101-000000/review_b.md"
out="$("$DS" similar --dest "$T/vault" --title "PartnerHub SSO guide")"
echo "$out" | grep -q "_reviews" && bad "similar must skip _reviews" || ok "similar skips _reviews"

# write: copy before every replace, atomic, no duplicate copy after prepare
F="$D/PartnerHub SSO Guide.md"
before="$(ls "$D/_versions" | wc -l | tr -d ' ')"
echo "draft one" > "$T/draft.md"
out="$("$DS" write --doc-file "$F" --input "$T/draft.md")"
after="$(ls "$D/_versions" | wc -l | tr -d ' ')"
[ "$(cat "$F")" = "draft one" ] && [ "$after" = "$before" ] && [ -d "$D/assets" ] \
  && ok "write after prepare replaces the doc without a second copy of the same text" || bad "write 1: $out ($before→$after)"
echo "draft two" > "$T/draft.md"
out="$("$DS" write --doc-file "$F" --input "$T/draft.md")"
arch="$(echo "$out" | j 'd["archived"]')"
[ "$(cat "$F")" = "draft two" ] && [ "$(cat "$arch")" = "draft one" ] \
  && ok "each later write copies the current text to _versions first" || bad "write 2: $out"
out="$("$DS" write --doc-file "$F" --input "$T/draft.md")"
[ "$(echo "$out" | j 'd["changed"]')" = "False" ] && ok "writing the same text changes nothing" || bad "write same: $out"
"$DS" write --doc-file "$T/vault/loose.md" --input "$T/draft.md" >/dev/null 2>&1; [ $? -eq 2 ] \
  && ok "write refuses a file outside its own doc folder" || bad "write outside folder"

# write --file: a file the calling skill owns (a digest in the record folder), never replaced
mkdir -p "$T/rec/sessions"; OWN="$T/rec/sessions/2026-12-05_abcd1234_x.digest.md"
echo "# Digest one" > "$T/d1.md"
out="$("$DS" write --file "$OWN" --input "$T/d1.md")"
[ "$(cat "$OWN")" = "# Digest one" ] && [ "$(python3 -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$OWN")" = "0o600" ] && [ ! -d "$T/rec/sessions/_versions" ] \
  && [ ! -d "$T/rec/sessions/assets" ] && [ "$(echo "$out" | j 'd["changed"]')" = "True" ] \
  && ok "write --file writes a file the caller owns, mode 600, with no doc folder parts" || bad "write --file: $out"
chmod 644 "$OWN"
[ "$("$DS" write --file "$OWN" --input "$T/d1.md" | j 'd["changed"]')" = "False" ] \
  && [ "$(python3 -c 'import os,sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$OWN")" = "0o600" ] \
  && ok "write --file with the same text changes nothing but makes the file private again" || bad "write --file same"
echo "# Digest two" > "$T/d2.md"
"$DS" write --file "$OWN" --input "$T/d2.md" >/dev/null 2>"$T/err"; rc=$?
[ $rc -eq 1 ] && [ "$(cat "$OWN")" = "# Digest one" ] && ok "write --file never replaces a file that holds other text" || bad "write --file replaced (rc=$rc)"
printf 'token: ghp_%s\n' "abcdefghijklmnopqrstuvwxyz0123456789AB" > "$T/d3.md"
"$DS" write --file "$T/rec/sessions/secret.digest.md" --input "$T/d3.md" >/dev/null 2>&1; rc=$?
[ $rc -eq 1 ] && [ ! -e "$T/rec/sessions/secret.digest.md" ] && ok "write --file refuses a draft with a secret" || bad "write --file secret rc=$rc"
"$DS" write --file "$T/nowhere/x.md" --input "$T/d1.md" >/dev/null 2>&1; [ $? -eq 1 ] && ok "write --file needs an existing folder" || bad "write --file folder"
"$DS" write --file "$OWN" --doc-file "$F" --input "$T/d1.md" >/dev/null 2>&1; [ $? -eq 2 ] && ok "write takes --file or --doc-file, not both" || bad "write both"
"$DS" write --input "$T/d1.md" >/dev/null 2>&1; [ $? -eq 2 ] && ok "write needs --file or --doc-file" || bad "write neither"
ls "$T/rec/sessions" | grep -q '\.tmp-' && bad "write --file left a temp file" || ok "write --file leaves no temp file behind"

# prepare --new, --existing, --type guide suffix, dest = doc folder
"$DS" prepare --dest "$T/vault/PartnerHub" --title "PartnerHub SSO Guide" --new >/dev/null; [ $? -eq 1 ] \
  && ok "prepare --new fails when the doc exists" || bad "prepare --new"
out="$("$DS" prepare --dest "$T/vault/PartnerHub" --title "PartnerHub SSO" --type guide --dry-run)"
[ "$(echo "$out" | j 'd["title"]')" = "PartnerHub SSO Guide" ] && [ "$(echo "$out" | j 'd["action"]')" = "update" ] \
  && ok "a guide title gets its suffix" || bad "suffix: $out"
out="$("$DS" prepare --dest "$D" --title "PartnerHub SSO Guide" --dry-run)"
[ "$(echo "$out" | j 'd["doc_dir"]')" = "$D" ] && ok "a destination that is the doc folder itself is not nested" || bad "nested: $out"
mkdir -p "$T/vault/Deep/Sub/Perm Sync Guide" && echo "x" > "$T/vault/Deep/Sub/Perm Sync Guide/Perm Sync Guide.md"
out="$("$DS" similar --dest "$T/vault" --title "Perm Sync" --type guide)"
ex="$(echo "$out" | j 'd["similar"][0]["existing"]')"
[ "$(echo "$out" | j 'd["similar"][0]["dest"]')" = "$T/vault/Deep/Sub" ] && ok "similar gives the folder of a nested doc" || bad "similar dest: $out"
out="$("$DS" prepare --existing "$ex" --dry-run)"
[ "$(echo "$out" | j 'd["action"]')" = "update" ] && echo "$out" | j 'd["doc_dir"]' | grep -q "Deep/Sub/Perm Sync" \
  && ok "prepare --existing updates the nested doc, not a new one" || bad "existing: $out"
out="$("$DS" prepare --dest "$T/vault" --title $'two\nlines #x' --dry-run)"
[ "$(echo "$out" | j 'd["title"]')" = "two lines -x" ] && ok "titles lose control characters and link-breaking marks" || bad "title: $out"

# check
printf 'fine line\ntoken: Bearer abcdefghijklmnopqrstuvwxyz123456\nCo-Authored-By: someone\npassword: <set in .env>\n' > "$T/c.md"
out="$("$DS" check --file "$T/c.md")"; rc=$?
[ $rc -eq 1 ] && [ "$(echo "$out" | j 'len(d["hits"])')" = "2" ] && ! echo "$out" | grep -q "abcdefghijklmnop" \
  && ok "check finds a token and an attribution line, hides the value, ignores a placeholder" || bad "check: rc=$rc $out"
"$DS" check --file "$T/draft.md" >/dev/null; [ $? -eq 0 ] && ok "check passes a clean file" || bad "check clean"

# meta: corrupt file is kept, --add appends
echo '{broken' > "$T/vault/PartnerHub/Old Note/meta.json"
"$DS" meta --doc-dir "$T/vault/PartnerHub/Old Note" --type guide >/dev/null; rc=$?
[ $rc -eq 1 ] && [ "$(cat "$T/vault/PartnerHub/Old Note/meta.json")" = "{broken" ] \
  && ok "a meta.json that does not parse is kept and the command fails" || bad "corrupt meta rc=$rc"
"$DS" meta --doc-dir "$D" --type guide --add 'reviews={"file":"a"}' >/dev/null
"$DS" meta --doc-dir "$D" --type guide --add 'reviews={"file":"b"}' >/dev/null
[ "$(j 'len(d["reviews"])' < "$D/meta.json")" = "2" ] && [ "$(j 'd["published"][0]["url"]' < "$D/meta.json")" = "u" ] \
  && ok "meta --add appends to the review history" || bad "meta add: $(cat "$D/meta.json")"
printf 'RESULT: done\nDoc: x\n{"result":"done","sources":[{"key":"S1","kind":"file","ref":"/a","copy":"/w/x"}]}\n' > "$T/write-result.txt"
"$DS" meta --doc-dir "$D" --type guide --source-file "$T/write-result.txt" >/dev/null
[ "$(j 'd["sources"][0]["ref"]+str("copy" in d["sources"][0])' < "$D/meta.json")" = "/aFalse" ] \
  && ok "meta --source-file reads a doc-write result and drops copy" || bad "meta result file: $(cat "$D/meta.json")"

# chat: dates, midnight, bad value, session id
cat > "$T/chat2.jsonl" <<'JL'
{"type":"user","timestamp":"2026-12-02T19:00:00Z","message":{"content":"day one"}}
{"type":"user","timestamp":"2026-12-03T18:30:00Z","message":{"content":"day two early"}}
{"type":"user","timestamp":"2026-12-03T23:30:00Z","message":{"content":"day two late"}}
{"type":"user","timestamp":"2026-12-04T00:30:00Z","message":{"content":"after midnight"}}
{"type":"user","timestamp":"2026-12-04T00:40:00Z","message":{"content":"<p>pasted html</p>"}}
JL
out="$(TZ=UTC "$DS" chat turns --transcript "$T/chat2.jsonl" --since 18:00 --until 19:30)"
[ "$(echo "$out" | j 'len(d["turns"])')" = "0" ] && ok "a bare HH:MM means the transcript's last day" || bad "bare time: $out"
out="$(TZ=UTC "$DS" chat turns --transcript "$T/chat2.jsonl" --since "2026-12-03 18:00" --until "2026-12-03 19:00")"
echo "$out" | j 'd["turns"][0]["text"]' | grep -qx "day two early" && [ "$(echo "$out" | j 'len(d["turns"])')" = "1" ] \
  && ok "a dated window picks the right day" || bad "dated window: $out"
out="$(TZ=UTC "$DS" chat turns --transcript "$T/chat2.jsonl" --since "2026-12-03 23:00" --until 00:35)"
[ "$(echo "$out" | j 'len(d["turns"])')" = "2" ] && ok "a window can cross midnight" || bad "midnight: $out"
out="$(TZ=UTC "$DS" chat turns --transcript "$T/chat2.jsonl" --since 00:39)"
echo "$out" | grep -q "pasted html" && ok "pasted HTML is kept as a user turn" || bad "html: $out"
"$DS" chat turns --transcript "$T/chat2.jsonl" --since "yesterday" >/dev/null 2>&1; [ $? -eq 2 ] \
  && ok "a time that does not parse exits 2" || bad "bad time"
mkdir -p "$T/cfg/projects/-some-repo" && cp "$T/chat2.jsonl" "$T/cfg/projects/-some-repo/abc12345-0000.jsonl"
cp "$T/chat.jsonl" "$T/cfg/projects/-some-repo/zzz-newer.jsonl"
out="$(CLAUDE_CONFIG_DIR="$T/cfg" HOME="$T" CLAUDE_CODE_SESSION_ID=abc12345-0000 "$DS" chat locate)"
[ "$(echo "$out" | j 'd["session_short"]')" = "abc12345" ] && [ "$(echo "$out" | j 'd["guessed"]')" = "False" ] \
  && ok "chat locate uses this session's id, not the newest file" || bad "locate: $out"
out="$(cd "$T" && mkdir -p some/repo && cd some/repo && CLAUDE_CONFIG_DIR="$T/cfg" HOME="$T" CLAUDE_CODE_SESSION_ID= "$DS" chat locate --cwd /some/repo)"
[ "$(echo "$out" | j 'd["guessed"]')" = "True" ] && [ "$(echo "$out" | j 'len(d["candidates"])')" = "2" ] \
  && ok "without a session id, chat locate marks its pick as guessed and lists candidates" || bad "guessed: $out"

( echo 0 > "$T/rc.txt" ) & "$DS" wait --file "$T/rc.txt" --max 20 | grep -q '"content": "0"' && ok "wait returns when the file appears" || bad "wait"
"$DS" wait --file "$T/never.txt" --max 1 >/dev/null; [ $? -eq 1 ] && ok "wait exits 1 after its limit" || bad "wait timeout"


# secret scanner: env-style names, formats, safe values
cat > "$T/s.md" <<'TXT'
DB_PASSWORD=Sup3rS3cretValue
PartnerHub_CLIENT_SECRET=abcd1234efgh5678
access token: 9f8e7d6c5b4a39281706
Authorization: Basic dXNlcjpwYXNzd29yZDEyMzQ=
mysql://app:hunter22@db.local/ats
ATATT3xFfGF0abcdefghijklmnopqrstu
TXT
out="$("$DS" check --file "$T/s.md")"
[ "$(echo "$out" | j 'len({h["line"] for h in d["hits"]})')" = "6" ] && ok "check finds env-style names, Basic auth, URL passwords and Atlassian tokens" || bad "secret forms: $out"
cat > "$T/safe.md" <<'TXT'
Password: generated once per run
password: required|min:8
api_key = config('services.partnerhub.key')
client_secret: quarterly schedule
The token lives in the macOS Keychain item confluence-api-token.
Example SSN: 123-45-6789
Secret: environment
TXT
out="$("$DS" check --file "$T/safe.md")"; rc=$?
[ $rc -eq 0 ] && ok "check ignores plain words, pointers, validation rules and example SSNs" || bad "false positives: $out"
printf 'Reviewed by Claude\nClaude wrote this section\n作者：Claude\n' > "$T/attr.md"
out="$("$DS" check --file "$T/attr.md")"
[ "$(echo "$out" | j 'len(d["hits"])')" = "3" ] && ok "check finds more AI attribution forms" || bad "attribution: $out"
python3 -c 'import json;print(json.dumps({"turns":[{"text":"key \"DB_PASSWORD=Sup3rS3cretValue\" here"}]}))' > "$T/w.json"
out="$("$DS" check --file "$T/w.json")"
[ "$(echo "$out" | j 'len(d["hits"])')" = "1" ] && ok "check reads a JSON file value by value" || bad "json check: $out"

# redaction in chat windows
cat > "$T/chat3.jsonl" <<'JL'
{"type":"user","timestamp":"2026-12-03T20:19:45Z","message":{"content":"use DB_PASSWORD=Sup3rS3cretValue please"}}
{"type":"user","timestamp":"2026-12-03T20:20:10Z","message":null}
JL
out="$(TZ=UTC "$DS" chat turns --transcript "$T/chat3.jsonl" --redact --until "2026-12-03 20:19")"
echo "$out" | j 'd["turns"][0]["text"]' | grep -q "\[redacted: password or secret value\]" && [ "$(echo "$out" | j 'd["redacted"]')" = "1" ] \
  && ! echo "$out" | grep -q "Sup3r" && ok "--redact hides secret values; an end minute keeps 20:19:45; a null message is skipped" || bad "redact: $out"

# write refuses a secret unless accepted; refuses empty and non-UTF-8 drafts
before="$(ls "$D/_versions" | wc -l | tr -d ' ')"
cp "$T/s.md" "$T/draft.md"
"$DS" write --doc-file "$F" --input "$T/draft.md" >/dev/null; rc=$?
[ $rc -eq 1 ] && [ "$(cat "$F")" = "draft two" ] && [ "$(ls "$D/_versions" | wc -l | tr -d ' ')" = "$before" ] \
  && ok "write refuses a draft with a secret and copies nothing to _versions" || bad "write secret rc=$rc"
cp "$T/safe.md" "$T/draft.md"; echo "Reviewed by Claude" >> "$T/draft.md"
out="$("$DS" write --doc-file "$F" --input "$T/draft.md" --accept-hits)"
[ "$(echo "$out" | j 'len(d["accepted_hits"])')" = "1" ] && ok "write --accept-hits writes and reports the accepted hits" || bad "accept: $out"
: > "$T/empty.md"; "$DS" write --doc-file "$F" --input "$T/empty.md" >/dev/null; [ $? -eq 1 ] && ok "write refuses an empty draft" || bad "empty draft"
printf '\xff\xfe bad' > "$T/bin.md"; "$DS" write --doc-file "$F" --input "$T/bin.md" >/dev/null; [ $? -eq 1 ] && ok "write refuses a draft that is not UTF-8" || bad "non-utf8"

# bare midnight window, strict --set, guide separator
cat > "$T/chat4.jsonl" <<'JL'
{"type":"user","timestamp":"2026-12-03T23:10:00Z","message":{"content":"late"}}
{"type":"user","timestamp":"2026-12-04T00:20:00Z","message":{"content":"later"}}
{"type":"user","timestamp":"2026-12-04T00:59:00Z","message":{"content":"last"}}
JL
out="$(TZ=UTC "$DS" chat turns --transcript "$T/chat4.jsonl" --since 23:00 --until 01:00)"
[ "$(echo "$out" | j 'len(d["turns"])')" = "3" ] && ok "two bare times can cross midnight" || bad "bare midnight: $out"
"$DS" meta --doc-dir "$D" --type guide --set 'languages=["en",' >/dev/null 2>&1; [ $? -eq 2 ] && ok "meta --set refuses a broken JSON value" || bad "strict set"
for t in "Perm Sync" "Perm Sync — Guide (EN+中文)" "Perm Sync-guide" "Perm Sync guide"; do
  out="$("$DS" prepare --dest "$T/vault" --title "$t" --type guide --dry-run)"
  [ "$(echo "$out" | j 'd["title"]')" = "Perm Sync Guide" ] || bad "guide title from '$t': $out"
done; ok "every guide title form becomes '<Topic> Guide'"

out="$("$DS" redact --input "$T/s.md" --output "$T/s-red.md")"
[ "$(echo "$out" | j 'd["redacted"]')" -ge 5 ] && ! grep -q "Sup3r\|hunter22" "$T/s-red.md" && "$DS" check --file "$T/s-red.md" >/dev/null \
  && ok "redact makes a copy with no secret left" || bad "redact file: $out $(cat "$T/s-red.md")"


# round 3: overlaps, more forms, placeholders, JSON keys, strict verdicts, pruning
printf 'password=abc12345-AKIAABCDEFGHIJKLMNOP-xyz98765\n' > "$T/ov.md"
"$DS" redact --input "$T/ov.md" --output "$T/ov-red.md" >/dev/null
! grep -q "abc12345\|xyz98765" "$T/ov-red.md" && ok "overlapping matches are redacted as one whole span" || bad "overlap: $(cat "$T/ov-red.md")"
cat > "$T/more.md" <<'TXT'
DB_PASSWORD="correct horse battery staple"
key AIzaSyA1234567890abcdefghijklmnopqrstu
sk_live_51Habcdefghijklmnop12
glpat-abcdefghij1234567890
SG.abcdefghijklmnop1234.abcdefghijklmnop5678
sessionid=9f8e7d6c5b4a3928
TXT
out="$("$DS" check --file "$T/more.md")"
[ "$(echo "$out" | j 'len({h["line"] for h in d["hits"]})')" = "6" ] && ok "check finds quoted passwords and Google/Stripe/GitLab/SendGrid/session values" || bad "more forms: $out"
printf 'client_secret: YOUR_CLIENT_SECRET_HERE\ntoken: example-token-for-documentation\n' > "$T/ph.md"
"$DS" check --file "$T/ph.md" >/dev/null && ok "documentation placeholders are not secrets" || bad "placeholders: $("$DS" check --file "$T/ph.md")"
echo '{"env": {"DB_PASSWORD": "Sup3rS3cretValue"}}' > "$T/k.json"
"$DS" check --file "$T/k.json" >/dev/null; [ $? -eq 1 ] && ok "a JSON key labels its value" || bad "json key"
python3 -c 'import json;print(json.dumps({"turns":[{"text":"use password=abc12345-AKIAABCDEFGHIJKLMNOP-x9 now"}]}))' > "$T/j.json"
"$DS" redact --input "$T/j.json" --output "$T/j-red.json" >/dev/null
python3 -c "import json;json.load(open('$T/j-red.json'))" && ok "a redacted JSON file is still valid JSON" || bad "json invalid: $(cat "$T/j-red.json")"
export EUREKA_DOC_WORK="$T/work"; mkdir -p "$T/work/2026-01-01T0000-old" "$T/work/keep-me"
touch -t 202601010000 "$T/work/2026-01-01T0000-old" "$T/work/keep-me"
out="$("$DS" workdir --title "New run")"
[ ! -e "$T/work/2026-01-01T0000-old" ] && [ -d "$T/work/keep-me" ] && [ -d "$(echo "$out" | j 'd["workdir"]')" ] \
  && ok "workdir removes old run folders and nothing else" || bad "prune: $out $(ls "$T/work")"
unset EUREKA_DOC_WORK


# Fable round 3: quoted keys, PHP arrows, env style, more forms; PartnerHub words are not secrets
cat > "$T/f3.md" <<'TXT'
{"password": "Xk92mmPq77aa"}
'password' => 'Zz92mmPq77aa',
APP_KEY=base64:abcdEFGH1234ijklMNOP5678qrstUVWX=
RINGCENTRAL_CLIENT_SECRET = 'aBcDeFgHiJkLmNoP'
DB_PASSWORD=correcthorsebattery
password: hunter2
the password is Xk92mmPq77
curl -u admin:Xk92mmPq77aa https://x
-----BEGIN PGP PRIVATE KEY BLOCK-----
TXT
out="$("$DS" check --file "$T/f3.md")"
[ "$(echo "$out" | j 'len({h["line"] for h in d["hits"]})')" = "9" ] && ok "check finds quoted keys, PHP arrows, env values, curl -u and PGP keys" || bad "f3 forms: $(echo "$out" | j 'sorted({h["line"] for h in d["hits"]})')"
cat > "$T/partnerhub.md" <<'TXT'
token_endpoint: https://idp.example.org/connect/token
subject_token_type=urn:ietf:params:oauth:token-type:access_token
PartnerHub_SECRET_ARN=arn:aws:secretsmanager:us-east-1:123:secret:x
private_key_path: /etc/ssl/private/key.pem
secret_name: app-staging-secret-v2
tokenTTL=3600seconds
We use Basic Authentication/Authorization for the old API.
The Bearer token-exchange/access-token flow comes later.
TXT
out="$("$DS" check --file "$T/partnerhub.md")"; rc=$?
[ $rc -eq 0 ] && ok "check passes ordinary PartnerHub auth docs (endpoints, URNs, ARNs, paths, names, TTLs)" || bad "partnerhub false positives: $out"
printf 'x "password": "Zz92mmPq77aa" y\n' > "$T/t.txt"
python3 -c 'import json;print(json.dumps({"type":"user","timestamp":"2026-12-03T10:00:00Z","message":{"content":open("'"$T"'/t.txt").read()}}))' > "$T/chat5.jsonl"
out="$("$DS" chat turns --transcript "$T/chat5.jsonl" --redact)"
! echo "$out" | grep -q "Zz92mm" && ok "--redact hides a quoted JSON password in a chat turn" || bad "chat redact json: $out"
out="$(TZ=UTC "$DS" chat turns --transcript "$T/chat4.jsonl" --since 23:00 --until "2026-12-03 22:00")"; rc=$?
[ $rc -eq 2 ] && ok "an end time before the start exits 2" || bad "until before since rc=$rc"
cp "$T/c.md" "$HOME/.doc-store-test-tilde.md" 2>/dev/null && { "$DS" check --file "~/.doc-store-test-tilde.md" >/dev/null; rc=$?; rm -f "$HOME/.doc-store-test-tilde.md"; [ $rc -eq 1 ] && ok "paths with ~ are expanded" || bad "tilde rc=$rc"; }
echo '[{"key":"S1","kind":"chat","topic":"Daniel'"'"'s plan"}]' > "$T/src.json"
"$DS" meta --doc-dir "$D" --type guide --source-file "$T/src.json" >/dev/null
[ "$(j 'd["sources"][0]["topic"]' < "$D/meta.json")" = "Daniel's plan" ] && ok "meta --source-file takes sources with quotes in them" || bad "source-file"
out="$("$DS" prepare --dest "$T/vault" --title "a:b" --dry-run)"
[ "$(echo "$out" | j 'd["title_typed"]')" = "a:b" ] && ok "prepare reports the title as typed when it was cleaned" || bad "typed: $out"




printf '# T\n\nThis serves as a crucial step in order to leverage it — not just faster, but smarter.\n- Check the log — Daniel\n- Run 5 – 10 times\n\n```\ndelve here\n```\nUse `utilize` as code.\n' > "$T/style.md"
out="$("$DS" check --file "$T/style.md")"
rules="$(echo "$out" | j '",".join(sorted({x["rule"] for x in d["style"]}))')"
[ "$rules" = "W20,W23,W24,W32,W33,W40" ] && [ "$(echo "$out" | j 'len([x for x in d["style"] if x["line"]>3])')" = "0" ] \
  && ok "style check finds the checked writing rules and skips code, owners and ranges" || bad "style: $rules $out"


printf '**Idea one.** Short sentence here.\nIt says "Leave out anything you did not run." Then a short one.\n' > "$T/style2.md"
out="$("$DS" check --file "$T/style2.md")"
[ "$(echo "$out" | j 'len(d["style"])')" = "0" ] && ok "style check ends sentences at bold lead-ins and inside quotes" || bad "style split: $out"

exit $fail
