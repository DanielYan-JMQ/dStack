#!/usr/bin/env bash
# Offline tests for bin/record (the record module) and hooks/record-session-hook.sh, in a throwaway
# folder with synthetic Claude Code transcripts. No model call.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
REC="$REPO/bin/record"
HOOK="$REPO/hooks/record-session-hook.sh"
fail=0
ok()  { echo "  ok: $1"; }
bad() { echo "  FAIL: $1"; fail=1; }
T="$(mktemp -d "${TMPDIR:-/tmp}/record-test.XXXXXX")" || { echo "  FAIL: mktemp failed"; exit 1; }
T="$(cd -- "$T" && pwd -P)" || exit 1
case "$(basename -- "$T")" in record-test.*) ;; *) echo "  FAIL: unexpected temp path $T"; exit 1;; esac
trap 'case "$(basename -- "$T")" in record-test.*) rm -rf -- "$T";; esac' EXIT
unset EUREKA_RECORD_ROOT EUREKA_RECORD EUREKA_RECORD_INCLUDE_HEADLESS EUREKA_RECORD_HOOK_FOREGROUND \
      EUREKA_RECORD_USER_LABEL EUREKA_RECORD_AI_LABEL EUREKA_RUN_ID EUREKA_FEATURE EUREKA_AGENT CLAUDE_CODE_SESSION_ID
export EUREKA_RECORD_ENV_FILE="$T/eureka.env" EUREKA_RECORD_CLAUDE_DIRS="$T/claude-a:$T/claude-b"
export EUREKA_PROGRESS_DIR="$T/progress"
mkdir -p "$T/claude-a/projects/-work-app" "$T/claude-b/projects/-work-other" "$T/work"
cd "$T/work" || exit 1
j() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }

echo "== record: no folder yet =="
out="$("$REC" add note --text hello 2>"$T/err")"; rc=$?
[ $rc -eq 0 ] && [ -z "$out" ] && grep -q "EUREKA_RECORD_ROOT is not set" "$T/err" \
  && ok "add without a folder warns and exits 0" || bad "no-root add: rc=$rc out=$out"
[ "$("$REC" where --json | j 'd["configured"]')" = "False" ] && ok "where reports not configured" || bad "where configured"
echo '{"hook_event_name":"Stop","transcript_path":"/nope"}' | "$REC" hook; [ $? -eq 0 ] && ok "hook without a folder exits 0" || bad "hook rc"
"$REC" add nosuchkind --text x 2>/dev/null; [ $? -eq 2 ] && ok "an unknown kind exits 2 even without a folder" || bad "unknown kind rc"

echo "== record: init =="
R="$T/records"
out="$("$REC" init --root "$R")"; rc=$?
[ $rc -eq 0 ] && grep -q "^EUREKA_RECORD_ROOT=$R$" "$T/eureka.env" && [ -d "$R/events" ] && [ -d "$R/sessions" ] \
  && [ -d "$R/.state" ] && [ -f "$R/README.md" ] && ok "init --root writes the .env line and the layout" || bad "init: $out"
[ "$(stat -f %Lp "$T/eureka.env")" = "600" ] && ok ".env stays mode 600" || bad ".env mode"
"$REC" init --root "$R" >/dev/null; [ "$(grep -c EUREKA_RECORD_ROOT "$T/eureka.env")" = "1" ] && ok "init again keeps one .env line" || bad "duplicate .env line"
[ "$("$REC" where --json | j 'd["root"]')" = "$R" ] && ok "where reads the root from the .env file" || bad "where root"
EUREKA_RECORD_ROOT="$T/other" "$REC" init --root "$R" >/dev/null 2>&1; [ $? -eq 2 ] && ok "init refuses when the environment names another root" || bad "init env clash"
mkdir -p "$T/home"; : > "$T/default.env"
HOME="$T/home" EUREKA_RECORD_ENV_FILE="$T/default.env" "$REC" init >/dev/null \
  && [ -d "$T/home/EurekaLib/sessions" ] && grep -q "^EUREKA_RECORD_ROOT=$T/home/EurekaLib$" "$T/default.env" \
  && ok "init with no folder set uses ~/EurekaLib" || bad "default init"

[ "$(stat -f %Lp "$R")" = "700" ] && [ "$(stat -f %Lp "$R/sessions")" = "700" ] && ok "the record folder is mode 700" || bad "folder mode $(stat -f %Lp "$R")"
mv "$R" "$R.away"; "$REC" add note --text x 2>"$T/err"; rc=$?
[ $rc -eq 0 ] && [ ! -e "$R" ] && grep -q "does not exist" "$T/err" && ok "a missing folder (disk not mounted) is never created by add" || bad "missing root rc=$rc"
mv "$R.away" "$R"

echo "== record: kinds and add =="
"$REC" kinds | grep -q "^decision" && ok "kinds lists decision" || bad "kinds"
[ "$("$REC" schema evidence | j 'd["prefix"]')" = "PRF" ] && ok "schema evidence: prefix PRF" || bad "schema"
"$REC" schema nope >/dev/null 2>&1; [ $? -eq 2 ] && ok "schema of an unknown kind exits 2" || bad "schema unknown"
id1="$("$REC" add decision --what "Use SubagentStart" --why "auto mode refuses PreToolUse input changes")"
id2="$("$REC" add decision --what "Keep raw transcripts" --why=default --decided_by user)"
[ "$id1" = "DEC-1" ] && [ "$id2" = "DEC-2" ] && ok "ids count per kind: $id1, $id2" || bad "ids $id1 $id2"
"$REC" add decision --what x 2>"$T/err"; rc=$?
[ $rc -eq 2 ] && grep -q -- "--why" "$T/err" && ok "a missing required field exits 2 and names it" || bad "missing field rc=$rc"
"$REC" add decision --what x --why y --colour red 2>/dev/null; [ $? -eq 2 ] && ok "an unknown field exits 2" || bad "unknown field"
"$REC" add evidence --claim c --result maybe 2>/dev/null; [ $? -eq 2 ] && ok "a value outside the list exits 2" || bad "enum"
"$REC" add note --text x --copy 2>/dev/null; [ $? -eq 2 ] && ok "--copy outside evidence exits 2" || bad "copy note"
"$REC" add note --text x --text y 2>/dev/null; [ $? -eq 2 ] && ok "a field given twice exits 2" || bad "twice"
"$REC" add note --json '[1]' 2>/dev/null; [ $? -eq 2 ] && ok "--json must be an object" || bad "json array"
"$REC" add note --json '{"text": {"password": "x"}}' 2>/dev/null; [ $? -eq 2 ] && ok "a --json value that is an object exits 2" || bad "json nested"
"$REC" add evidence --claim c --result pass --path "$T/work" --copy=1 2>/dev/null; [ $? -eq 2 ] && ok "--copy takes no value" || bad "copy=1"
[ "$("$REC" add note --json '{"text": "from json"}')" = "NTE-1" ] && ok "--json fields work" || bad "json add"
echo "probe ok" > "$T/probe.log"
pid="$("$REC" add evidence --claim "probe passes" --result pass --level L4 --command "probe.sh" --path "$T/probe.log" --copy)"
row="$("$REC" query --id "$pid" --json)"
sha="$(shasum -a 256 "$T/probe.log" | cut -d' ' -f1)"
[ "$(echo "$row" | j 'd["sha256"]')" = "$sha" ] && [ -f "$R/$(echo "$row" | j 'd["copy_path"]')" ] \
  && ok "evidence --path adds sha256 and --copy keeps a copy" || bad "evidence: $row"
"$REC" add evidence --claim c --result pass --path "$T/none.log" 2>/dev/null; [ $? -eq 2 ] && ok "evidence --path to a missing file exits 2" || bad "missing path"
"$REC" add note --text "the token is ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789ab" >/dev/null 2>"$T/err"
grep -q "ghp_ABCD" "$R"/events/*/*.jsonl && bad "a secret reached the events file" || ok "secret values are redacted"
grep -q "redacted" "$T/err" && ok "add says that it redacted" || bad "no redaction notice"
[ "$(stat -f %Lp "$(ls "$R"/events/*/*.jsonl | head -1)")" = "600" ] && ok "event files are mode 600" || bad "event file mode"

echo "== record: context keys =="
mkdir -p "$T/work/docs/agora/feat-x/outputs"
( cd "$T/work/docs/agora/feat-x/outputs" && CLAUDE_CODE_SESSION_ID=sess-123 EUREKA_RUN_ID=run-9 EUREKA_AGENT=builder \
    "$REC" add lesson --text "detect the feature" >/dev/null )
row="$("$REC" query --kind lesson --json)"
[ "$(echo "$row" | j 'd["feature"], d["run_id"], d["session_id"], d["agent"]')" = "feat-x run-9 sess-123 builder" ] \
  && ok "feature from docs/agora/<feature>/, run, session and agent from the environment" || bad "context: $row"
EUREKA_FEATURE=feat-env "$REC" add note --text n1 --feature feat-flag >/dev/null
[ "$("$REC" query --feature feat-flag --json | j 'd["text"]')" = "n1" ] && ok "--feature overrides the environment" || bad "feature override"

git init -q "$T/main" && git -C "$T/main" commit -q --allow-empty -m init && git -C "$T/main" worktree add -q "$T/wt" -b side 2>/dev/null
( cd "$T/wt" && "$REC" add note --text "from a worktree" >/dev/null )
row="$("$REC" query --grep "from a worktree" --json)"
[ "$(echo "$row" | j 'd["repo"]')" = "$T/main" ] && [ "$(echo "$row" | j 'd["worktree"]')" = "$T/wt" ] && [ "$(echo "$row" | j 'd["branch"]')" = "side" ] \
  && ok "repo is the main repo, worktree and branch are the worktree's" || bad "worktree keys: $row"
[ "$("$REC" query --repo "$T/main" --grep worktree | wc -l | tr -d ' ')" = "1" ] && ok "query --repo matches the main repo" || bad "query repo"

echo "== record: query =="
[ "$("$REC" query --kind decision | wc -l | tr -d ' ')" = "2" ] && ok "query --kind" || bad "query kind"
fix="$("$REC" add decision --what "Keep raw transcripts 90 days" --why "user changed it" --replaces DEC-2)"
"$REC" query --kind decision | grep -q "^DEC-2 " && bad "a replaced record still shows" || ok "a replaced record is hidden"
"$REC" query --kind decision --all | grep -q "^DEC-2 .*replaced by $fix" && ok "--all shows it, with the record that replaced it" || bad "--all"
"$REC" query --id DEC-2 | grep -q "^DEC-2 " && ok "--id shows a replaced record" || bad "--id replaced"
"$REC" add decision --what w --why y --replaces DEC-99 2>"$T/err"; [ $? -eq 2 ] && grep -q "no such record" "$T/err" && ok "--replaces a missing id exits 2" || bad "replaces missing"
"$REC" add note --text t --replaces DEC-1 2>"$T/err"; [ $? -eq 2 ] && grep -q "not a note" "$T/err" && ok "--replaces a record of another kind exits 2" || bad "replaces kind"
"$REC" add decision --what w --why y --replaces DEC-2 2>"$T/err"; [ $? -eq 2 ] && grep -q "already replaced" "$T/err" && ok "--replaces a record already replaced exits 2" || bad "replaces twice"
[ "$("$REC" query --kind decision --limit 1 --json | j 'd["id"]')" = "$fix" ] && ok "--limit keeps the newest" || bad "limit"
[ "$("$REC" query --grep subagentstart --json | j 'd["id"]')" = "DEC-1" ] && ok "--grep ignores case" || bad "grep"
"$REC" query --since yesterday 2>/dev/null; [ $? -eq 2 ] && ok "a bad --since exits 2" || bad "since"
[ -z "$("$REC" query --until 2000-01-01)" ] && ok "--until filters by date" || bad "until"
seq 1 20 | xargs -P 10 -I{} "$REC" add note --text "parallel {}" >"$T/ids"
[ "$(sort -u "$T/ids" | wc -l | tr -d ' ')" = "20" ] && ok "20 parallel adds get 20 different ids" || bad "parallel ids"
[ "$("$REC" query --grep parallel | wc -l | tr -d ' ')" = "20" ] && ok "and 20 whole lines" || bad "parallel lines"
base="$("$REC" add lesson --text "to be replaced")"
( "$REC" add lesson --text r1 --replaces "$base" >/dev/null 2>&1 & "$REC" add lesson --text r2 --replaces "$base" >/dev/null 2>&1 & wait )
[ "$("$REC" query --kind lesson --all --json | grep -c "\"replaces\": \"$base\"")" = "1" ] && ok "two corrections at once: only one replaces the record" || bad "double replace"
rm "$R/.state/counters.json"
[ "$("$REC" add decision --what after --why "counters lost")" = "DEC-4" ] && ok "a lost counter continues after the highest id" || bad "counter recovery"

echo "== record: session capture =="
S1="11111111-aaaa-4bbb-8ccc-000000000001"
S2="22222222-aaaa-4bbb-8ccc-000000000002"
S3="33333333-aaaa-4bbb-8ccc-000000000003"
TR1="$T/claude-a/projects/-work-app/$S1.jsonl"
python3 - "$TR1" "$S1" <<'EOF'
import json, sys
path, sid = sys.argv[1], sys.argv[2]
n = [0]
def line(o, ts):
    n[0] += 1
    o.setdefault("uuid", "00000000-0000-4000-8000-%012d" % n[0])
    o.update({"sessionId": sid, "timestamp": "2026-12-05T%s:00.000Z" % ts, "entrypoint": "cli",
              "cwd": "/work/app", "gitBranch": "feature/x"})
    return json.dumps(o)
human = {"kind": "human"}
rows = [
    line({"type": "user", "origin": human, "message": {"role": "user", "content":
          "First request: build the thing.<system-reminder>hidden reminder</system-reminder>"}}, "14:00"),
    line({"type": "assistant", "message": {"content": [{"type": "thinking", "thinking": "secret thoughts"}]}}, "14:01"),
    line({"type": "assistant", "message": {"content": [{"type": "text", "text": "Reading the code first."}]}}, "14:01"),
    line({"type": "assistant", "message": {"content": [{"type": "tool_use", "name": "Bash", "input": {"command": "ls"}}]}}, "14:02"),
    line({"type": "user", "message": {"content": [{"type": "tool_result", "content": "TOOL OUTPUT"}]}}, "14:02"),
    line({"type": "assistant", "message": {"content": [{"type": "text", "text": "Done: the thing is built."}]}}, "14:03"),
    line({"type": "user", "origin": {"kind": "task-notification"}, "message": {"content": "<task-notification>bg done</task-notification>"}}, "14:04"),
    line({"type": "user", "origin": {"kind": "peer"}, "isMeta": True, "message": {"content": "Another Claude session sent a message: PEER TEXT"}}, "14:04"),
    line({"type": "user", "isCompactSummary": True, "message": {"content": "This session is being continued from a previous conversation. SUMMARY TEXT"}}, "14:05"),
    line({"type": "user", "isMeta": True, "message": {"content": "<local-command-caveat>Caveat text</local-command-caveat>"}}, "14:05"),
    line({"type": "user", "origin": human, "message": {"content": "<command-message>eureka:fix</command-message>\n<command-name>/eureka:fix</command-name>\n<command-args>PROJ-123</command-args>"}}, "14:06"),
    line({"type": "attachment", "attachment": {"type": "queued_command", "prompt": "also make it short", "origin": human,
          "source_uuid": "00000000-0000-4000-8000-900000000001", "timestamp": "2026-12-05T14:07:00.000Z"}}, "14:07"),
    line({"type": "user", "origin": human, "message": {"content": "also make it short"}}, "14:08"),
    line({"type": "attachment", "attachment": {"type": "queued_command", "prompt": "<task-notification>x</task-notification>",
          "source_uuid": "00000000-0000-4000-8000-900000000002"}}, "14:08"),
    line({"type": "attachment", "attachment": {"type": "queued_command", "prompt": "what is the status", "origin": human,
          "source_uuid": "00000000-0000-4000-8000-900000000003", "timestamp": "2026-12-05T14:09:00.000Z"}}, "14:09"),
    line({"type": "user", "origin": human, "message": {"content": [{"type": "text", "text": "see this screenshot"}, {"type": "image", "source": {}}]}}, "14:10"),
    line({"type": "user", "isMeta": True, "message": {"content": "[Image: original 1420x2901, displayed at 1261x2576.]"}}, "14:10"),
    line({"type": "user", "isSidechain": True, "origin": human, "message": {"content": "SIDECHAIN TEXT"}}, "14:10"),
    line({"type": "user", "origin": human, "message": {"content": "my key is sk-ant-ABCDEFGHIJKLMNOPQRSTUVWXYZ012345"}}, "14:11"),
    line({"type": "user", "message": {"content": "an older transcript line with no origin field"}}, "14:12"),
    line({"type": "user", "origin": human, "message": {"content": "I pasted this: <command-name>/x</command-name> and more words after it"}}, "14:13"),
    line({"type": "attachment", "attachment": {"type": "queued_command", "origin": human, "prompt": [{"type": "text", "text": "queued as blocks"}, {"type": "image"}],
          "source_uuid": "00000000-0000-4000-8000-900000000004", "timestamp": "2026-12-05T14:14:00.000Z"}}, "14:14"),
    line({"type": "ai-title", "aiTitle": "Build the thing"}, "14:12"),
]
open(path, "w").write("\n".join(rows) + "\n")
EOF
mkdir -p "$T/claude-a/projects/-work-app/$S1/subagents"
echo '{"type":"user","origin":{"kind":"human"},"uuid":"00000000-0000-4000-8000-999999999999","timestamp":"2026-12-05T14:00:00Z","message":{"content":"SUBAGENT FILE"}}' \
  > "$T/claude-a/projects/-work-app/$S1/subagents/agent-1.jsonl"
out="$("$REC" session-sync --all)"
[ "$(echo "$out" | j 'd["messages_added"]')" = "12" ] && ok "first sync copies 12 messages" || bad "first sync: $out"
F="$("$REC" session path "$S1")"
[ -f "$F" ] && case "$F" in "$R"/sessions/2026/12/2026-12-05_11111111_*.md) true;; *) false;; esac \
  && ok "session file at sessions/<yyyy>/<mm>/<date>_<id8>_<title>.md" || bad "path $F"
for want in "First request: build the thing." "Reading the code first." "Done: the thing is built." \
            "/eureka:fix PROJ-123" "also make it short" "what is the status" "see this screenshot" "[image]" \
            "an older transcript line with no origin field" "**User** ·" "**Claude** ·" \
            "and more words after it" "queued as blocks"; do
  grep -qF -- "$want" "$F" || bad "missing in the copy: $want"
done
ok "kept: prompts, reply text between tool calls, slash command, queued prompts, image mark, old-format line"
for nope in "hidden reminder" "secret thoughts" "TOOL OUTPUT" "Bash" "bg done" "PEER TEXT" "SUMMARY TEXT" \
            "Caveat text" "SIDECHAIN TEXT" "SUBAGENT FILE" "sk-ant-ABCD" "task-notification" "displayed at"; do
  grep -qF -- "$nope" "$F" && bad "dropped text is in the copy: $nope"
done
ok "dropped: reminders, thinking, tool calls and output, notifications, peers, summaries, caveats, image notes, sidechains, subagents"
grep -q "redacted" "$F" && ok "a secret in a prompt is redacted" || bad "secret not redacted"
[ "$(grep -c '^also make it short$' "$F")" = "2" ] && ok "a queued prompt and the same text typed later are both kept" || bad "queued and typed"
[ "$(grep -c '^\*\*Claude\*\*' "$F")" = "1" ] && ok "reply blocks of one turn share one heading" || bad "AI headings"
row="$("$REC" sessions --json)"
[ "$(echo "$row" | j 'd["title"], d["messages"], d["profile"], d["branch"]')" = "Build the thing 12 claude-a feature/x" ] \
  && ok "index: title, count, profile, branch" || bad "index: $row"

out="$("$REC" session-sync --all)"; [ "$(echo "$out" | j 'd["messages_added"]')" = "0" ] && ok "a second sync adds nothing" || bad "resync: $out"
out="$("$REC" session-sync --all --force)"; [ "$(echo "$out" | j 'd["messages_added"]')" = "0" ] && ok "a forced re-read adds nothing (ids)" || bad "force: $out"

printf '%s' '{"type":"user","origin":{"kind":"human"},"uuid":"00000000-0000-4000-8000-000000000101","timestamp":"2026-12-05T15:00:00Z","entrypoint":"cli","message":{"content":"half written line"}}' >> "$TR1"
out="$("$REC" session-sync --session "$S1")"; [ "$(echo "$out" | j 'd["messages_added"]')" = "0" ] && ok "a line without its newline waits" || bad "partial: $out"
printf '\n' >> "$TR1"
out="$("$REC" session-sync --session "$S1")"; [ "$(echo "$out" | j 'd["messages_added"]')" = "1" ] && ok "it is copied once complete" || bad "complete: $out"

head -n 3 "$TR1" > "$TR1.tmp" && mv "$TR1.tmp" "$TR1"
echo '{"type":"user","origin":{"kind":"human"},"uuid":"00000000-0000-4000-8000-000000000102","timestamp":"2026-12-05T15:05:00Z","entrypoint":"cli","message":{"content":"after a rewrite"}}' >> "$TR1"
out="$("$REC" session-sync --session "$S1")"
[ "$(echo "$out" | j 'd["messages_added"]')" = "1" ] && [ "$(grep -c 'First request' "$F")" = "1" ] \
  && ok "a shorter transcript is read again with no duplicates" || bad "rewrite: $out"

cp "$TR1" "$T/claude-a/projects/-work-app/$S1.orphaned-1-abc.jsonl"
echo '{"type":"user","origin":{"kind":"human"},"uuid":"00000000-0000-4000-8000-000000000103","timestamp":"2026-12-05T15:06:00Z","entrypoint":"cli","message":{"content":"only in the orphaned file"}}' >> "$T/claude-a/projects/-work-app/$S1.orphaned-1-abc.jsonl"
"$REC" session-sync --all >/dev/null
[ "$(grep -c 'only in the orphaned file' "$F")" = "1" ] && [ "$(grep -c 'after a rewrite' "$F")" = "1" ] \
  && ok "an orphaned file joins its session, with no duplicates" || bad "orphaned"

cp "$R/.state/sync.json" "$T/sync.saved"
echo '{"type":"user","origin":{"kind":"human"},"uuid":"00000000-0000-4000-8000-000000000104","timestamp":"2026-12-05T15:07:00Z","entrypoint":"cli","message":{"content":"written before a crash"}}' >> "$TR1"
"$REC" session-sync --session "$S1" >/dev/null
cp "$T/sync.saved" "$R/.state/sync.json"      # as if the process died after the append, before the state save
"$REC" session-sync --session "$S1" >/dev/null
[ "$(grep -c 'written before a crash' "$F")" = "1" ] && ok "a lost state save after the append writes no duplicate" || bad "crash duplicate"
chmod 500 "$(dirname "$F")"; chmod 400 "$F"
echo '{"type":"user","origin":{"kind":"human"},"uuid":"00000000-0000-4000-8000-000000000105","timestamp":"2026-12-05T15:08:00Z","entrypoint":"cli","message":{"content":"while the disk was read-only"}}' >> "$TR1"
out="$("$REC" session-sync --session "$S1")"; rc=$?
chmod 700 "$(dirname "$F")"; chmod 600 "$F"
[ $rc -eq 1 ] && [ "$(echo "$out" | j 'd["errors"]')" = "1" ] && ok "a failed append is reported (exit 1)" || bad "failed append: rc=$rc $out"
"$REC" session-sync --session "$S1" >/dev/null
grep -q "while the disk was read-only" "$F" && ok "and the message is copied on the next run, not lost" || bad "message lost after a failed append"
python3 - "$TR1" <<'EOF'
import sys
p = sys.argv[1]; s = open(p).read()
s = s.replace("First request: build the thing.", "First request: build THE thing.")
open(p, "w").write(s.replace("00000000-0000-4000-8000-000000000001", "00000000-0000-4000-8000-0000000000a1", 1))  # same size
EOF
"$REC" session-sync --session "$S1" >/dev/null
grep -q "build THE thing" "$F" && ok "a same-size rewrite is noticed and read again" || bad "same-size rewrite missed"

python3 - "$TR1" <<'EOF'
import json, sys
p = sys.argv[1]
pad = json.dumps({"type": "progress", "pad": "x" * 70000})
open(p, "a").write(pad + "\n" + json.dumps({"type": "user", "origin": {"kind": "human"}, "uuid": "00000000-0000-4000-8000-0000000000b1",
    "timestamp": "2026-12-05T15:10:00Z", "entrypoint": "cli", "message": {"content": "after the padding"}}) + "\n")
EOF
"$REC" session-sync --session "$S1" >/dev/null
python3 - "$TR1" <<'EOF'
import sys
p = sys.argv[1]; s = open(p).read()
s = s.replace("after the padding", "AFTER the padding").replace("0000000000b1", "0000000000b2")   # same size, past 64 KiB
open(p, "w").write(s)
EOF
"$REC" session-sync --session "$S1" >/dev/null
grep -q "AFTER the padding" "$F" && ok "a rewrite past the first 64 KiB is noticed too" || bad "late rewrite missed"

S7="77777777-aaaa-4bbb-8ccc-000000000007"; TR7="$T/claude-a/projects/-work-app/$S7.jsonl"
echo '{"type":"user","origin":{"kind":"human"},"uuid":"00000000-0000-4000-8000-000000000701","timestamp":"2026-12-05T16:40:00Z","entrypoint":"cli","message":{"content":"crash before the first index save"}}' > "$TR7"
cp "$R/sessions/index.jsonl" "$T/index.saved"; cp "$R/.state/sync.json" "$T/sync.saved7"
"$REC" session-sync --session "$S7" >/dev/null
cp "$T/index.saved" "$R/sessions/index.jsonl"; cp "$T/sync.saved7" "$R/.state/sync.json"
"$REC" session-sync --session "$S7" >/dev/null
row="$("$REC" sessions --json --grep 77777777)"
[ "$(echo "$row" | j 'd["messages"], d["first"] is not None')" = "1 True" ] && [ "$(ls "$R"/sessions/2026/12/ | grep -c 77777777)" = "1" ] \
  && ok "a crash before the first index save: one file, and the row has its count and dates" || bad "index after crash: $row"

TR2="$T/claude-b/projects/-work-other/$S2.jsonl"
echo '{"type":"user","origin":{"kind":"human"},"uuid":"00000000-0000-4000-8000-000000000201","timestamp":"2026-12-05T16:00:00Z","entrypoint":"sdk-cli","message":{"content":"headless prompt"}}' > "$TR2"
"$REC" session-sync --all >/dev/null
"$REC" sessions | grep -q 22222222 && bad "a headless session was copied" || ok "headless sessions are skipped"
"$REC" session-sync --session "$S2" --include-headless >/dev/null
"$REC" sessions --json | grep -q '"headless": true' && ok "--include-headless copies it, marked headless" || bad "include headless"

S6="66666666-aaaa-4bbb-8ccc-000000000006"
echo '{"type":"user","origin":{"kind":"human"},"uuid":"00000000-0000-4000-8000-000000000601","timestamp":"2026-12-05T16:30:00Z","entrypoint":"cli","message":{"content":"ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789ab is my token"}}' > "$T/claude-a/projects/-work-app/$S6.jsonl"
"$REC" session-sync --session "$S6" >/dev/null
ls "$R"/sessions/2026/12/ | grep -qi "ghp_\|abcdefghij" && bad "a secret reached a file name" || ok "a secret in the first prompt stays out of the file name"
grep -qi "ghp_ABCD" "$R/sessions/index.jsonl" "$R"/sessions/2026/12/*66666666*.md && bad "a secret reached the index or the heading" || ok "and out of the index and the heading"

S8="88888888-aaaa-4bbb-8ccc-000000000008"
printf '%s\n%s\n' '{"type":"user","origin":{"kind":"human"},"uuid":"00000000-0000-4000-8000-000000000801","timestamp":"2026-12-05T16:50:00Z","entrypoint":"cli","cwd":"/odd/\ud83d/dir","message":{"content":"odd title"}}' \
  '{"type":"ai-title","aiTitle":"Odd \udc00 title"}' > "$T/claude-a/projects/-work-app/$S8.jsonl"
out="$("$REC" session-sync --session "$S8")"
[ "$(echo "$out" | j 'd["errors"]')" = "0" ] && "$REC" sessions --grep 88888888 | grep -q "Odd" && ok "a lone surrogate in a title or cwd does not break the index" || bad "surrogate title: $out"

echo "== record: hook =="
TR3="$T/claude-a/projects/-work-app/$S3.jsonl"
echo '{"type":"user","origin":{"kind":"human"},"uuid":"00000000-0000-4000-8000-000000000301","timestamp":"2026-12-05T17:00:00Z","entrypoint":"cli","message":{"content":"hook session"}}' > "$TR3"
echo '{"type":"custom-title","customTitle":"My named session"}' >> "$TR3"
payload="{\"hook_event_name\":\"Stop\",\"session_id\":\"$S3\",\"transcript_path\":\"$TR3\"}"
start=$(python3 -c 'import time; print(time.time())')
echo "$payload" | bash "$HOOK"; rc=$?
took=$(python3 -c "import time; print(round(time.time()-$start, 2))")
[ $rc -eq 0 ] && python3 -c "import sys; sys.exit(0 if $took < 1.5 else 1)" && ok "the hook returns at once (${took}s) with exit 0" || bad "hook took ${took}s rc=$rc"
for _ in $(seq 1 50); do "$REC" sessions | grep -q 33333333 && break; sleep 0.1; done
"$REC" sessions | grep -q "33333333.*My named session" && ok "the background copy lands, with the custom title" || bad "background copy missing"
echo '{"type":"user","origin":{"kind":"human"},"uuid":"00000000-0000-4000-8000-000000000302","timestamp":"2026-12-05T17:01:00Z","entrypoint":"cli","message":{"content":"second hook turn"}}' >> "$TR3"
echo "$payload" | EUREKA_RECORD=0 EUREKA_RECORD_HOOK_FOREGROUND=1 bash "$HOOK"
grep -q "second hook turn" "$("$REC" session path "$S3")" && ok "(session path syncs first)" || bad "session path sync"
echo '{"type":"user","origin":{"kind":"human"},"uuid":"00000000-0000-4000-8000-000000000303","timestamp":"2026-12-05T17:02:00Z","entrypoint":"cli","message":{"content":"third hook turn"}}' >> "$TR3"
echo "$payload" | EUREKA_RECORD=0 EUREKA_RECORD_HOOK_FOREGROUND=1 bash "$HOOK"
grep -q "third hook turn" "$R"/sessions/2026/12/*33333333*.md && bad "EUREKA_RECORD=0 still copied" || ok "EUREKA_RECORD=0 turns the hook off"
echo "$payload" | EUREKA_RECORD_HOOK_FOREGROUND=1 bash "$HOOK"
grep -q "third hook turn" "$R"/sessions/2026/12/*33333333*.md && ok "Stop copies the new turn" || bad "Stop foreground"
echo 'not json' | bash "$HOOK"; [ $? -eq 0 ] && ok "bad hook input exits 0" || bad "bad input"
echo "{\"hook_event_name\":\"SessionStart\"}" | EUREKA_RECORD_HOOK_FOREGROUND=1 bash "$HOOK"; [ $? -eq 0 ] && ok "SessionStart sweeps and exits 0" || bad "SessionStart"
S5="55555555-aaaa-4bbb-8ccc-000000000005"; TR5="$T/claude-a/projects/-work-app/$S5.jsonl"
for i in 1 2 3 4 5; do echo "{\"type\":\"user\",\"origin\":{\"kind\":\"human\"},\"uuid\":\"00000000-0000-4000-8000-00000000050$i\",\"timestamp\":\"2026-12-05T17:1$i:00Z\",\"entrypoint\":\"cli\",\"message\":{\"content\":\"parallel message $i\"}}"; done > "$TR5"
( "$REC" session-sync --all >/dev/null & "$REC" session-sync --session "$S5" >/dev/null & echo "{\"hook_event_name\":\"SessionEnd\",\"transcript_path\":\"$TR5\"}" | EUREKA_RECORD_HOOK_FOREGROUND=1 bash "$HOOK" & wait )
[ "$(grep -c '^parallel message' "$(ls "$R"/sessions/2026/12/*55555555*.md)")" = "5" ] && ok "three syncs at once (sweep, session, SessionEnd) write each message once" || bad "parallel sync"

echo "== record: read the copies =="
"$REC" search "make it short" | grep -q "11111111" && ok "search finds a message and names its session" || bad "search"
"$REC" search "nothing like this" | grep -q . && bad "search found a missing text" || ok "search with no hit prints nothing"
D="$("$REC" session path "$S1" --digest)"
case "$D" in *_11111111_*.digest.md) ok "session path --digest: next to the session file";; *) bad "digest path $D";; esac
"$REC" session path 99999999 >/dev/null 2>&1; [ $? -eq 1 ] && ok "an unknown session exits 1" || bad "unknown session"
"$REC" session show "$S1" | grep -q "First request" && ok "session show prints the conversation" || bad "session show"
V="$("$REC" session show "$S1" --role user)"
echo "$V" | grep -q "First request" && ! echo "$V" | grep -q "Reading the code first" && ok "session show --role user keeps only the user's messages" || bad "role user"
V="$("$REC" session show "$S1" --role ai)"
echo "$V" | grep -q "Reading the code first" && ! echo "$V" | grep -q "First request" && ok "session show --role ai keeps only the AI's replies" || bad "role ai"
V="$("$REC" session show "$S1" --since 2026-12-05T14:08:00Z)"
echo "$V" | grep -q "also make it short" && ! echo "$V" | grep -q "First request" && echo "$V" | grep -q "earlier messages left out" \
  && ok "session show --since keeps messages from that minute on, and says how many it left out" || bad "since time"
V="$("$REC" session outline "$S1")"
echo "$V" | grep -qE '^1\. 2026-12-05 [0-9:]{5} User \(line [0-9]+\): First request' && echo "$V" | grep -q "messages shown" \
  && ok "session outline: one numbered line per message" || bad "outline: $V"
"$REC" session show "$S1" --role bot >/dev/null 2>&1; [ $? -eq 2 ] && ok "a wrong --role is a usage error" || bad "bad role"
"$REC" session show "$S1" --since last-digest | grep -q "First request" && ok "--since last-digest with no digest shows everything" || bad "last-digest none"
touch "$D"
[ "$("$REC" add digest --of_session "$S1" --path "$D" --summary "built the thing")" = "DIG-1" ] && ok "a digest record" || bad "digest add"
V="$("$REC" session show "$S1" --since last-digest 2>"$T/err")"
echo "$V" | grep -q "First request" && grep -q "no usable upto" "$T/err" && ok "a digest with no upto: --since last-digest shows the whole session and says so" || bad "last-digest no upto"
FID="$(grep -o 'id:[0-9a-f-]\{36\}' "$F" | head -1 | cut -c4-)"; touch "$T/dig-upto.md"
"$REC" add digest --of_session "$S1" --path "$T/dig-upto.md" --upto "$FID" >/dev/null
V="$("$REC" session show "$S1" --since last-digest)"
! echo "$V" | grep -q "<!-- id:$FID -->" && echo "$V" | grep -q "also make it short" && echo "$V" | grep -q "after message $FID" && echo "$V" | grep -q "last message id: " \
  && ok "--since last-digest cuts right after the digest's upto message" || bad "upto cut"
rm "$T/dig-upto.md"
V="$("$REC" session outline "$S1" --role user)"
echo "$V" | grep -q "First request" && ! echo "$V" | grep -q "Reading the code first" && echo "$V" | grep -q "last message id: " \
  && ok "session outline takes --role and names the last message id" || bad "outline role"
python3 - "$REPO/modules/record/record.py" <<'PYT' && ok "views: id cut keeps the rest of a long reply, unknown labels stay, pointers, a later message is kept" || bad "views unit"
import importlib.util, os, sys, datetime as dt
spec = importlib.util.spec_from_file_location("rec", sys.argv[1]); r = importlib.util.module_from_spec(spec); spec.loader.exec_module(r)
I = lambda n: "00000000-0000-4000-8000-%012d" % n
text = ("# T\n\nSession `x` · /w · started 2026-12-05 09:00 EST\n\n"
        "---\n**User** · 2026-12-05 09:00 <!-- id:%s -->\n\nfirst ask\n\n"
        "---\n**Claude** · 2026-12-05 09:01 <!-- id:%s -->\n\nworking\n\n<!-- id:%s -->\nstill working\n\n"
        "<!-- id:%s -->\nLATE PART of the reply\nnothing special here\nchanged `~/Tools/x/y.md` and `record.py`; the decision stands\n\n"
        "---\n**Daniel** · 2026-12-05 09:30 <!-- id:%s -->\n\nold label ask\n\n"
        "---\n**User** · 2026-12-05 10:00 <!-- id:%s -->\n\nAFTER digest\n") % (I(1), I(2), I(3), I(4), I(5), I(6))
cut = r.view_session(text, upto=I(3))
assert "LATE PART" in cut and "(continued)" in cut and "first ask" not in cut and "still working" not in cut, cut
assert "AFTER digest" in cut
oc = r.view_session(text, upto=I(3), outline=True)
want = text.count("\n", 0, text.find("<!-- id:%s -->" % I(6))) + 1
assert "AFTER digest" in oc and "(line %d)" % want in oc, oc
u = r.view_session(text, role="user")
assert "old label ask" in u and "first ask" in u and "working" not in u and "label not current: Daniel" in u, u
o = r.view_session(text, outline=True)
assert "`~/Tools/x/y.md`" in o and "nothing special" not in o and "last message id: %s" % I(6) in o, o
t = r.view_session(text, since=dt.datetime(2026, 12, 5, 9, 45).astimezone())
assert "AFTER digest" in t and "first ask" not in t, t
t2 = r.view_session(text, since=dt.datetime(2026, 12, 5, 9, 10).astimezone())
assert "LATE PART" in t2, "a reply that started before the cut is kept while the next head is after it"
PYT
echo "first digest" > "$D"
printf '# Digest\n\nSession `%s`\n' "$S1" > "$("$REC" session path "$S1" --digest)"
python3 - "$R" "$S1" <<'EOF'
import json, sys
root, sid = sys.argv[1], sys.argv[2]
rows = [json.loads(l) for l in open(root + "/sessions/index.jsonl")]
open(root + "/sessions/index.jsonl", "w").write("".join(json.dumps(r) + "\n" for r in rows if r["session_id"] != sid))
EOF
"$REC" session-sync --session "$S1" --force >/dev/null
[ "$("$REC" sessions --json --grep 11111111 | j 'd["file"]')" = "${F#$R/}" ] && ok "a lost index row reuses the session file, never a digest" || bad "lost row picked $("$REC" sessions --json --grep 11111111 | j 'd["file"]')"
D2="$("$REC" session path "$S1" --digest)"
case "$D2" in *_11111111_*.digest-3.md) ok "a second digest gets a new file; the first is kept";; *) bad "digest 2 path $D2";; esac
echo '{"type":"user","origin":{"kind":"human"},"uuid":"00000000-0000-4000-8000-0000000000c1","timestamp":"2026-12-05T15:20:00Z","entrypoint":"cli","message":{"content":"not readable yet"}}' >> "$T/claude-a/projects/-work-app/$S1.jsonl"
chmod 000 "$T/claude-a/projects/-work-app/$S1.jsonl"
"$REC" session show "$S1" >/dev/null 2>"$T/err"; rc=$?
chmod 600 "$T/claude-a/projects/-work-app/$S1.jsonl"
[ $rc -eq 1 ] && grep -q "may be stale" "$T/err" && ok "session show fails when the latest messages could not be copied" || bad "stale show rc=$rc"
"$REC" status --json | j 'd["sessions"] >= 3 and d["records"]["decision"] == 4' | grep -q True && ok "status counts sessions and records" || bad "status"

echo "== record: archive =="
S4="44444444-aaaa-4bbb-8ccc-000000000004"
TR4="$T/claude-a/projects/-work-app/$S4.jsonl"
echo '{"type":"user","origin":{"kind":"human"},"uuid":"00000000-0000-4000-8000-000000000401","timestamp":"2025-01-10T10:00:00Z","entrypoint":"cli","message":{"content":"an old session about invoices\r\nwith a Windows line end and a lone \ud83d surrogate"}}' > "$TR4"
"$REC" session-sync --all >/dev/null
OLD="$("$REC" session path "$S4")"
echo "old digest" > "${OLD%.md}.digest.md"
mkdir -p "$R/events/2025"; echo '{"id":"NTE-900","kind":"note","ts":"2025-01-10T10:00:00-05:00","text":"old note"}' > "$R/events/2025/01.jsonl"
out="$("$REC" archive --older-than 90)"
echo "$out" | grep -q "would archive 3 file" && [ -f "$OLD" ] && ok "archive without --apply lists 3 files and changes nothing" || bad "dry: $out"
"$REC" archive --older-than 0 >/dev/null 2>&1; [ $? -eq 2 ] && ok "--older-than 0 exits 2" || bad "days 0"
"$REC" archive --older-than 90 --apply >/dev/null 2>&1; [ $? -eq 2 ] && [ -f "$OLD" ] && ok "--apply without a token exits 2 and changes nothing" || bad "apply without token"
"$REC" archive --older-than 90 --apply --token wrong >/dev/null 2>&1; [ $? -eq 2 ] && [ -f "$OLD" ] && ok "a wrong token changes nothing" || bad "wrong token"
token="$("$REC" archive --older-than 90 --json | j 'd["token"]')"
"$REC" archive --older-than 30 --apply --token "$token" >/dev/null 2>&1; [ $? -eq 2 ] && ok "a token is only good for the same --older-than" || bad "token days"
token="$("$REC" archive --older-than 90 --json | j 'd["token"]')"
echo '{"id":"NTE-901","kind":"note","ts":"2025-02-10T10:00:00-05:00","text":"appeared after the listing"}' > "$R/events/2025/02.jsonl"
"$REC" archive --older-than 90 --apply --token "$token" >/dev/null 2>"$T/err"; rc=$?
[ $rc -eq 2 ] && grep -q "changed since the listing" "$T/err" && [ -f "$OLD" ] && ok "a token is refused when the list of files changed" || bad "plan pin rc=$rc"
rm "$R/events/2025/02.jsonl"
token="$("$REC" archive --older-than 90 --json | j 'd["token"]')"
mkdir -p "$R/archive/events/2025"; echo "other" | gzip > "$R/archive/events/2025/01.jsonl.gz"
"$REC" archive --older-than 90 --apply --token "$token" >/dev/null 2>"$T/err"; rc=$?
[ $rc -eq 1 ] && [ -f "$R/events/2025/01.jsonl" ] && grep -q "already exists" "$T/err" && [ ! -e "$OLD" ] \
  && ok "an archive copy that already exists with other content is never overwritten; the rest goes on" || bad "existing dest: rc=$rc"
"$REC" query --id NTE-900 | grep -q "old note" && ok "the month that could not be archived is still read from its live file" || bad "live month after failure"
rm "$R/archive/events/2025/01.jsonl.gz"
[ ! -e "${OLD%.md}.digest.md" ] && ok "the digest was archived with its session" || bad "digest left live"
"$REC" archive --older-than 90 --apply --token "$("$REC" archive --older-than 90 --json | j 'd["token"]')" >/dev/null
[ ! -e "$OLD" ] && [ -f "$R/archive/${OLD#$R/}.gz" ] && [ ! -e "$R/events/2025/01.jsonl" ] && [ -f "$R/archive/events/2025/01.jsonl.gz" ] \
  && ok "--apply moves them into archive/ as .gz" || bad "apply"
gzip -dc "$R/archive/${OLD#$R/}.gz" | grep -q 'old session about invoices'  && ok "the .gz reads back" || bad "gz content"
"$REC" search invoices | grep -q 44444444 && ok "search reads archived sessions" || bad "search archive"
"$REC" query --id NTE-900 | grep -q "old note" && ok "query reads archived event months" || bad "query archive"
[ -f "$F" ] && ok "recent sessions stay" || bad "recent session archived"
"$REC" session-sync --all --force >/dev/null
[ -f "$R/archive/${OLD#$R/}.gz" ] && [ ! -e "$OLD" ] && ok "a forced sweep with nothing new leaves archived sessions archived" || bad "force sweep restored"
echo '{"type":"user","origin":{"kind":"human"},"uuid":"00000000-0000-4000-8000-000000000402","timestamp":"2026-12-05T18:00:00Z","entrypoint":"cli","message":{"content":"resumed after a long time"}}' >> "$TR4"
"$REC" session-sync --session "$S4" >/dev/null
[ -f "$OLD" ] && [ ! -e "$R/archive/${OLD#$R/}.gz" ] && grep -q "old session about invoices" "$OLD" && grep -q "resumed after a long time" "$OLD" \
  && [ -f "${OLD%.md}.digest.md" ] && ok "a resumed archived session is restored with its digest, then appended" || bad "restore"
# an archive that stopped after the index named the .gz but before the live file was removed
python3 - "$R" "$S4" <<'EOF'
import gzip, json, os, sys
root, sid = sys.argv[1], sys.argv[2]
rows = [json.loads(l) for l in open(root + "/sessions/index.jsonl")]
for r in rows:
    if r["session_id"] == sid:
        live = os.path.join(root, r["file"]); gz = os.path.join(root, "archive", r["file"] + ".gz")
        os.makedirs(os.path.dirname(gz), exist_ok=True)
        gzip.open(gz, "wb").write(open(live, "rb").read())
        r["file"] = "archive/" + r["file"] + ".gz"
open(root + "/sessions/index.jsonl", "w").write("".join(json.dumps(r) + "\n" for r in rows))
EOF
[ "$("$REC" search "resumed after a long" | grep -c 44444444)" = "1" ] && ok "search reads such a session once, not twice" || bad "search duplicate after a stopped archive"
"$REC" session show "$S4" | grep -q "resumed after a long time" && [ ! -e "$R/archive/${OLD#$R/}.gz" ] && ok "session show repairs it to one live file" || bad "repair"
python3 - "$R" "$S4" <<'EOF'
import gzip, json, os, sys
root, sid = sys.argv[1], sys.argv[2]
rows = [json.loads(l) for l in open(root + "/sessions/index.jsonl")]
for r in rows:
    if r["session_id"] == sid:
        gz = os.path.join(root, "archive", r["file"] + ".gz")
        gzip.open(gz, "wb").write(b"different content that exists only here")
        r["file"] = "archive/" + r["file"] + ".gz"
open(root + "/sessions/index.jsonl", "w").write("".join(json.dumps(r) + "\n" for r in rows))
EOF
"$REC" session show "$S4" >/dev/null 2>"$T/err"; rc=$?
[ $rc -eq 1 ] && [ -f "$R/archive/${OLD#$R/}.gz" ] && grep -q "differ" "$T/err" && ok "a .gz that differs from the live file is never deleted" || bad "differing gz: rc=$rc"

echo "== record: usage =="
"$REC" >/dev/null 2>&1; [ $? -eq 2 ] && ok "no command exits 2" || bad "no command"
"$REC" frob >/dev/null 2>&1; [ $? -eq 2 ] && ok "an unknown command exits 2" || bad "unknown command"
"$REC" session-sync >/dev/null 2>&1; [ $? -eq 2 ] && ok "session-sync needs one source" || bad "sync usage"
"$REC" query --limit x >/dev/null 2>&1; [ $? -eq 2 ] && ok "a bad --limit exits 2" || bad "limit usage"

exit $fail
