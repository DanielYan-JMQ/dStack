#!/usr/bin/env bash
# Offline tests for bin/eureka-setup and hooks/notify-discord.sh, in a throwaway copy of the repo.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$HERE/.." && pwd)"
fail=0
ok()  { echo "  ok: $1"; }
bad() { echo "  FAIL: $1"; fail=1; }

T="$(mktemp -d "${TMPDIR:-/tmp}/eureka-setup-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT
R="$T/repo"; H="$T/home"
mkdir -p "$R/bin" "$H/.claude/hooks" "$H/.claude-personal"
cp -R "$SRC/hooks" "$R/hooks"; cp "$SRC/bin/eureka-setup" "$R/bin/"; mkdir -p "$R/modules"; cp -R "$SRC/modules/worker" "$R/modules/worker"; cp -R "$SRC/modules/record" "$R/modules/record"; mkdir -p "$R/modules/document"; cp -R "$SRC/modules/document/scripts" "$R/modules/document/scripts"; cp "$SRC/.env.example" "$R/"
export EUREKA_SETUP_HOME="$H"
unset EUREKA_WORKER_RULES EUREKA_WORKER_FILE EUREKA_RECORD_ROOT EUREKA_RECORD EUREKA_RECORD_ENV_FILE EUREKA_RECORD_CLAUDE_DIRS
echo "old hook" > "$H/.claude/hooks/notify-discord.sh"
echo '{"model": "opus", "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "bash /somewhere/else/notify-discord.sh"}]}]}}' > "$H/.claude/settings.json"
echo '{"theme": "light"}' > "$H/.claude-personal/settings.json"

echo "== eureka-setup =="

"$R/bin/eureka-setup" status >/dev/null; [ $? -eq 1 ] && ok "status reports work to do" || bad "status should exit 1 before setup"
[ ! -e "$R/.env" ] && ok "status changes nothing" || bad "status created .env"

"$R/bin/eureka-setup" --dry-run >"$T/dry"
[ ! -e "$R/.env" ] && [ ! -L "$H/.claude/hooks/notify-discord.sh" ] && grep -q "would link\|would replace" "$T/dry" \
  && ok "--dry-run reports and changes nothing" || bad "--dry-run changed something"

"$R/bin/eureka-setup" >"$T/run1"; rc=$?
[ $rc -eq 1 ] && grep -q "EUREKA_DISCORD_WEBHOOK_URL is not set" "$T/run1" && ok "placeholder URL counts as unset" || bad "unset value not reported (rc=$rc)"
[ -f "$R/.env" ] && [ "$(stat -f %Lp "$R/.env")" = "600" ] && ok ".env created from the example, mode 600" || bad ".env missing or wrong mode"
[ "$(python3 -c "import os;print(os.path.realpath('$H/.claude/hooks/notify-discord.sh'))")" = "$(python3 -c "import os;print(os.path.realpath('$R/hooks/notify-discord.sh'))")" ] \
  && ok "hook is a link into the repo" || bad "hook not linked"
ls "$H/.claude/backups"/eureka-setup-*/.claude__hooks__notify-discord.sh >/dev/null 2>&1 && ok "replaced hook backed up" || bad "old hook not backed up"
python3 - "$H" <<'PY' && ok "registered once per event in both profiles; other keys kept" || bad "settings.json registration wrong"
import json, sys
h = sys.argv[1]
c = json.load(open(h + "/.claude/settings.json")); p = json.load(open(h + "/.claude-personal/settings.json"))
assert c["model"] == "opus" and p["theme"] == "light"
def n(d, event, name):  # registrations of one hook file on one event
    return sum(1 for g in d["hooks"].get(event, []) for x in g["hooks"] if x["command"].split("/")[-1] == name)
for d in (c, p):
    for event in ("Stop", "Notification"):
        assert n(d, event, "notify-discord.sh") == 1, (event, d)   # the existing registration counts
        assert n(d, event, "progress-hook.sh") == 1, (event, d)
    groups = [g for g in d["hooks"]["SubagentStart"] if g["hooks"][0]["command"].endswith("worker-rules-hook.sh")]
    assert len(groups) == 1 and "matcher" not in groups[0], groups
    for event in ("Stop", "SessionEnd", "SessionStart"):
        assert n(d, event, "record-session-hook.sh") == 1, (event, d)
PY

"$R/bin/eureka-setup" >/dev/null
python3 -c "import json;d=json.load(open('$H/.claude-personal/settings.json'));assert sum(len(g['hooks']) for g in d['hooks']['Stop'])==3 and len(d['hooks']['SubagentStart'])==1" \
  && ok "a second run adds nothing" || bad "second run duplicated a registration"

# The hook: no URL or the placeholder posts nothing; a real one from .env is used.
mkdir -p "$T/bin"; printf '#!/bin/sh\necho "$@" >> "%s/curl.log"\n' "$T" > "$T/bin/curl"; chmod +x "$T/bin/curl"
payload='{"hook_event_name":"Stop","cwd":"/x/demo"}'
echo "$payload" | PATH="$T/bin:$PATH" bash "$H/.claude/hooks/notify-discord.sh"
[ ! -e "$T/curl.log" ] && ok "hook stays silent with the placeholder URL" || bad "hook posted to the placeholder"
sed -i '' 's#^EUREKA_DISCORD_WEBHOOK_URL=.*#EUREKA_DISCORD_WEBHOOK_URL=https://example.invalid/hook#' "$R/.env"
sed -i '' 's#^EUREKA_DOC_VAULT=.*#EUREKA_DOC_VAULT=/tmp/vault#' "$R/.env"
echo "$payload" | PATH="$T/bin:$PATH" bash "$H/.claude/hooks/notify-discord.sh"
grep -q "https://example.invalid/hook" "$T/curl.log" 2>/dev/null && grep -q "demo" "$T/curl.log" && ok "hook reads the URL from .env through the link" || bad "hook did not use .env URL"
echo "$payload" | EUREKA_DISCORD_WEBHOOK_URL=https://env.invalid/x PATH="$T/bin:$PATH" bash "$H/.claude/hooks/notify-discord.sh"
grep -q "https://env.invalid/x" "$T/curl.log" && ok "environment variable overrides .env" || bad "env override ignored"

# The worker-rules hook, run through the link setup made, finds worker.md in the repo copy.
echo '{"hook_event_name":"SubagentStart","agent_id":"a","agent_type":"Explore"}' | bash "$H/.claude/hooks/worker-rules-hook.sh" \
  | grep -q 'eureka:worker-rules' && ok "worker-rules hook works through its link" || bad "worker-rules hook silent through its link"

[ -d "$H/EurekaLib/sessions" ] && [ -d "$H/EurekaLib/.state" ] && grep -q '^EUREKA_RECORD_ROOT=~/EurekaLib$' "$R/.env" \
  && ok "a new .env keeps ~/EurekaLib and setup creates that folder" || bad "default record folder not created"
sed -i '' '/^EUREKA_RECORD_ROOT=/d' "$R/.env"
"$R/bin/eureka-setup" status >"$T/st"; [ $? -eq 1 ] && grep -q "sets it to ~/EurekaLib" "$T/st" && ok "status names the default for an older .env" || bad "status on older .env"
want="$(python3 -c 'import os, sys; print(os.path.abspath(sys.argv[1]))' "$H/EurekaLib")"   # TMPDIR may end in /
"$R/bin/eureka-setup" >/dev/null; grep -qxF "EUREKA_RECORD_ROOT=$want" "$R/.env" && ok "setup adds the default folder to an older .env" || bad "older .env not given the default"
sed -i '' "s#^EUREKA_RECORD_ROOT=.*#EUREKA_RECORD_ROOT=$T/records#" "$R/.env"
"$R/bin/eureka-setup" status >"$T/st"; [ $? -eq 1 ] && grep -q "record folder" "$T/st" && ok "status reports a record folder without its layout" || bad "status missed the record layout"
"$R/bin/eureka-setup" >/dev/null; [ -d "$T/records/sessions" ] && [ -d "$T/records/.state" ] && ok "setup creates the record folder layout" || bad "record layout not created"

# The record hook, run through the link setup made, copies a session into the folder from .env.
mkdir -p "$T/claude/projects/-x"; TRS="$T/claude/projects/-x/55555555-aaaa-4bbb-8ccc-000000000005.jsonl"
echo '{"type":"user","origin":{"kind":"human"},"uuid":"00000000-0000-4000-8000-000000000501","timestamp":"2026-12-05T10:00:00Z","entrypoint":"cli","message":{"content":"hello through the link"}}' > "$TRS"
echo "{\"hook_event_name\":\"Stop\",\"transcript_path\":\"$TRS\"}" | EUREKA_RECORD_HOOK_FOREGROUND=1 EUREKA_RECORD_CLAUDE_DIRS="$T/claude" bash "$H/.claude/hooks/record-session-hook.sh"
grep -rq "hello through the link" "$T/records/sessions" && ok "record hook works through its link" || bad "record hook silent through its link"

"$R/bin/eureka-setup" status >/dev/null; [ $? -eq 0 ] && ok "status is clean after setup" || bad "status not clean after setup"

# A registration with the wrong matcher is reported, then replaced; a hook sharing its group stays.
python3 - "$H" <<'EOF'
import json, sys
f = sys.argv[1] + "/.claude-personal/settings.json"
d = json.load(open(f))
d["hooks"]["SubagentStart"] = [{"matcher": "Explore", "hooks": [
    {"type": "command", "command": "bash /x/other-hook.sh"},
    {"type": "command", "command": "bash /y/worker-rules-hook.sh"}]}]
json.dump(d, open(f, "w"))
EOF
"$R/bin/eureka-setup" status >/dev/null; [ $? -eq 1 ] && ok "status reports a wrong matcher" || bad "status missed a wrong matcher"
python3 - "$H" <<'EOF'
import json, sys
f = sys.argv[1] + "/.claude-personal/settings.json"
d = json.load(open(f))
d["hooks"]["SubagentStart"].append({"hooks": [{"type": "command", "command": "bash /z/worker-rules-hook.sh"}]})
json.dump(d, open(f, "w"))
EOF
"$R/bin/eureka-setup" status >/dev/null; [ $? -eq 1 ] && ok "status reports a correct registration next to a stale one" || bad "status passed with a stale duplicate"
"$R/bin/eureka-setup" >/dev/null
python3 - "$H" <<'EOF' && ok "setup replaces a wrong matcher and keeps the other hook" || bad "wrong matcher not repaired"
import json, sys
g = json.load(open(sys.argv[1] + "/.claude-personal/settings.json"))["hooks"]["SubagentStart"]
assert g[0] == {"matcher": "Explore", "hooks": [{"type": "command", "command": "bash /x/other-hook.sh"}]}, g
assert len(g) == 2 and "matcher" not in g[1] and g[1]["hooks"][0]["command"].endswith("worker-rules-hook.sh"), g
EOF

exit $fail
