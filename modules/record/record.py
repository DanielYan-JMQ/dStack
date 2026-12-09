#!/usr/bin/env python3
"""
record — keep every kind of eureka data in one local folder you own.

The folder is EUREKA_RECORD_ROOT (env, else the eureka-stack .env). It holds the conversation of
every Claude session (copied from the transcripts by hooks), and typed records that skills and
sessions add: decisions, evidence, facts, findings, questions, amendments, lessons, notes.
Module doc: modules/record/README.md. What to record and when: modules/record/record-as-you-go.md.

Setup:
  record init [--root PATH]          create the folder layout; --root also writes EUREKA_RECORD_ROOT
                                     to the eureka .env
  record where [--json]              the root and the keys a record made here would carry
  record status [--json]             counts, last sync, recent sync errors

Typed records:
  record kinds                       every kind, and when to write it
  record schema KIND                 the fields of one kind
  record add KIND --field VALUE ...  append one record; prints its id (DEC-12, PRF-7, ...)
        [--json '{"field": ...}']    fields as JSON (merged with the flags)
        [--feature F] [--run R] [--session S]    override the context keys
        evidence only: --path FILE (sha256 and size are added) and --copy (keep a copy in the root)
  record query [--kind K] [--id ID] [--session S] [--run R] [--feature F] [--repo PATH]
               [--since DATE] [--until DATE] [--grep TEXT] [--all] [--limit N] [--json]
                                     --all also shows records that a later record replaced

Sessions (the conversation only: your messages and the AI's visible replies):
  record session-sync [--transcript FILE | --session ID | --all] [--include-headless] [--quiet]
                     [--force]       --force reads the transcripts again from the start (ids stop
                                     duplicates)
  record sessions [--since DATE] [--grep TEXT] [--limit N] [--json]
  record session path [ID] [--digest]   the session file (default: this session), synced first; an
                                     archived session is brought back to sessions/ first
  record session show [ID] [--role user|ai] [--since TIME|last-digest]
                                     print the session's conversation; --role keeps one side;
                                     --since keeps messages from that minute on (last-digest: from
                                     the newest digest record of the session; none = all)
  record session outline [ID] [--role user|ai] [--since TIME|last-digest]
                                     one line per message (time, who, first words), and under it
                                     the lines that name a commit, a path or a decision
  record search TEXT [--since DATE] [--limit N] [--json]
  record hook                        Claude Code hook (payload on stdin); always exits 0 at once

Archive (started by you only, through /eureka:record-archive):
  record archive --older-than DAYS [--json]          list what would be compressed, and a token
  record archive --older-than DAYS --apply --token T compress them into archive/ (.gz). The token
                                     comes from a listing of the last hour, so a compress always
                                     follows a listing the user saw. A file is removed only after its
                                     compressed copy reads back the same

Exit: 0 ok, or the root is not set (a warning on stderr; nothing is written, work never stops for it)
      1 a failure the caller must see (a file cannot be written, a session is unknown)
      2 usage: an unknown kind or field, a missing required field, a bad value
Env: EUREKA_RECORD_ROOT · EUREKA_RECORD=0 turns the hook off · EUREKA_RECORD_ENV_FILE (the .env to
     read and write; default <eureka-stack>/.env) · EUREKA_RECORD_CLAUDE_DIRS (colon-separated Claude
     config folders to scan; default $CLAUDE_CONFIG_DIR, ~/.claude-personal, ~/.claude) ·
     EUREKA_RECORD_USER_LABEL (default User) · EUREKA_RECORD_AI_LABEL (default Claude) ·
     EUREKA_RECORD_INCLUDE_HEADLESS=1 · EUREKA_RECORD_HOOK_FOREGROUND=1 (tests: sync inside the hook)
"""
import datetime as dt
import errno
import fcntl
import glob
import gzip
import hashlib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.realpath(__file__))))
MODULE = os.path.join(ROOT, "modules", "record")
KINDS_FILE = os.path.join(MODULE, "kinds.json")
CONTEXT_KEYS = ("ts", "session_id", "run_id", "repo", "worktree", "branch", "feature", "agent")
OVERRIDES = {"feature": "feature", "run": "run_id", "session": "session_id"}
LAYOUT = ("events", "sessions", "evidence", "archive", ".state")
UUID_FILE = re.compile(r"^([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})(?:\.[^/]*)?\.jsonl$")
WRAPPER_TAGS = ("<local-command-", "<task-notification", "<user-prompt-submit-hook", "<bash-",
                "<command-message", "<system-reminder")
ID_COMMENT = re.compile(r"<!-- id:([0-9a-f-]{36})")


class Usage(Exception):
    pass


class Fail(Exception):
    pass


# ---------------------------------------------------------------- config and paths

def env_file():
    return os.environ.get("EUREKA_RECORD_ENV_FILE") or os.path.join(ROOT, ".env")


def env_value(name, default=None):
    if os.environ.get(name):
        return os.environ[name]
    try:
        for line in open(env_file(), encoding="utf-8"):
            line = line.strip()
            if line.startswith(name + "="):
                value = re.sub(r"\s+#.*$", "", line.split("=", 1)[1]).strip().strip('"').strip("'")
                if value and "<" not in value:
                    return value
    except OSError:
        pass
    return default


DEFAULT_ROOT = "~/EurekaLib"     # what `record init` and eureka-setup use when no folder is named


def record_root():
    value = env_value("EUREKA_RECORD_ROOT")
    return os.path.abspath(os.path.expanduser(value)) if value else None


def need_root(quiet=False):
    """The record root, or None (with a warning) when it is not set or its folder is missing.
    A missing folder is never created here: it may be a disk that is not mounted."""
    root = record_root()
    if not root:
        if not quiet:
            print("record: EUREKA_RECORD_ROOT is not set, so nothing was recorded. "
                  "Run `record init --root <folder>`.", file=sys.stderr)
        return None
    if not os.path.isdir(root):
        if not quiet:
            print("record: the record folder %s does not exist (a disk not mounted?), so nothing was "
                  "recorded. Run `record init` to create it." % root, file=sys.stderr)
        return None
    return root


def make_layout(root):
    os.makedirs(root, mode=0o700, exist_ok=True)
    os.chmod(root, 0o700)
    for d in LAYOUT:
        path = os.path.join(root, d)
        os.makedirs(path, mode=0o700, exist_ok=True)
        os.chmod(path, 0o700)
    readme = os.path.join(root, "README.md")
    if not os.path.exists(readme):
        atomic_write(readme, open(os.path.join(MODULE, "root-readme.md"), encoding="utf-8").read())


def atomic_write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = "%s.tmp-%d" % (path, os.getpid())
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8", newline="") as fh:
        fh.write(text.encode("utf-8", "replace").decode("utf-8"))
        fh.flush()
        os.fsync(fh.fileno())
    os.replace(tmp, path)


class Lock:
    """An exclusive lock on <root>/.state/<name>.lock, waiting up to `wait` seconds."""

    def __init__(self, root, name, wait=30):
        self.path = os.path.join(root, ".state", name + ".lock")
        self.wait = wait

    def __enter__(self):
        os.makedirs(os.path.dirname(self.path), exist_ok=True)
        self.fh = open(self.path, "a")
        end = time.time() + self.wait
        while True:
            try:
                fcntl.flock(self.fh, fcntl.LOCK_EX | fcntl.LOCK_NB)
                return self
            except OSError as exc:
                if exc.errno not in (errno.EAGAIN, errno.EACCES) or time.time() > end:
                    self.fh.close()
                    raise Fail("the record folder is busy (%s); try again" % self.path)
                time.sleep(0.05)

    def __exit__(self, *_):
        fcntl.flock(self.fh, fcntl.LOCK_UN)
        self.fh.close()


def now_local():
    return dt.datetime.now().astimezone()


def iso(t):
    return t.isoformat(timespec="seconds")


def parse_ts(value):
    if not isinstance(value, str):
        return None
    try:
        t = dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    return (t if t.tzinfo else t.astimezone()).astimezone()


def parse_day(value, flag, end=False):
    """'YYYY-MM-DD' or an ISO time → aware local datetime. A bare day as --until covers the whole day."""
    t = parse_ts(value)
    if t is None:
        raise Usage("%s is not a date: %r (use YYYY-MM-DD)" % (flag, value))
    if end and re.fullmatch(r"\d{4}-\d{2}-\d{2}", value.strip()):
        t = t.replace(hour=23, minute=59, second=59)
    return t


# ---------------------------------------------------------------- redaction (shared with doc-store)

_DOC_STORE = None


def redact(text):
    """doc-store's redaction: secret values become [redacted: <what>]. Returns (text, count)."""
    global _DOC_STORE
    if _DOC_STORE is None:
        path = os.path.join(ROOT, "modules", "document", "scripts", "doc-store.py")
        spec = importlib.util.spec_from_file_location("eureka_doc_store", path)
        _DOC_STORE = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(_DOC_STORE)
    return _DOC_STORE.redact(text)


# ---------------------------------------------------------------- context keys

def run_cmd(args, cwd=None):
    try:
        out = subprocess.run(args, cwd=cwd, capture_output=True, text=True, timeout=3)
        return out.stdout.strip() if out.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return ""


def current_run():
    if os.environ.get("EUREKA_RUN_ID"):
        return os.environ["EUREKA_RUN_ID"]
    try:
        sys.path.insert(0, os.path.join(ROOT, "modules", "progress"))
        import progress_core  # noqa: E402
        return progress_core.resolve_run() or None
    except Exception:
        return None


def feature_from(path):
    """docs/agora/<feature>/... → <feature> (not the shared context folder)."""
    parts = os.path.abspath(path).split(os.sep)
    for i in range(len(parts) - 2):
        if parts[i] == "docs" and parts[i + 1] == "agora" and parts[i + 2] not in ("context", ""):
            return parts[i + 2]
    return None


def context():
    cwd = os.getcwd()
    worktree = run_cmd(["git", "rev-parse", "--show-toplevel"], cwd) or None
    repo = None
    if worktree:
        common = run_cmd(["git", "rev-parse", "--path-format=absolute", "--git-common-dir"], cwd)
        repo = os.path.dirname(common) if common.endswith("/.git") else worktree
    return {
        "ts": iso(now_local()),
        "session_id": os.environ.get("CLAUDE_CODE_SESSION_ID") or None,
        "run_id": current_run(),
        "repo": repo,
        "worktree": worktree,
        "branch": (run_cmd(["git", "branch", "--show-current"], cwd) or None) if worktree else None,
        "feature": os.environ.get("EUREKA_FEATURE") or feature_from(cwd),
        "agent": os.environ.get("EUREKA_AGENT") or None,
    }


# ---------------------------------------------------------------- kinds

def kinds():
    return json.load(open(KINDS_FILE, encoding="utf-8"))["kinds"]


def cmd_kinds(args):
    if args:
        raise Usage("usage: record kinds")
    for name, k in kinds().items():
        print("%-10s %s" % (name, k["when"]))
        print("%-10s required: %s; optional: %s" % ("", ", ".join(k["required"]),
                                                   ", ".join(f for f in k["optional"] if f != "replaces")))


def cmd_schema(args):
    if len(args) != 1:
        raise Usage("usage: record schema KIND")
    k = kinds().get(args[0])
    if not k:
        raise Usage("unknown kind %r; `record kinds` lists them" % args[0])
    print(json.dumps({"kind": args[0], **k, "context": list(CONTEXT_KEYS)}, indent=2, ensure_ascii=False))


# ---------------------------------------------------------------- add

def parse_fields(args):
    """--key value / --key=value pairs and --json '{...}'; --copy is a flag. Values are text,
    numbers or true/false: an object or a list is refused, so every text value can be redacted."""
    fields, flags, i = {}, set(), 0
    while i < len(args):
        tok = args[i]
        if not tok.startswith("--") or tok == "--":
            raise Usage("expected --field VALUE, got %r" % tok)
        key, eq, val = tok[2:].partition("=")
        key = key.replace("-", "_")
        if key == "copy":
            if eq:
                raise Usage("--copy takes no value")
            flags.add("copy")
            i += 1
            continue
        if not eq:
            if i + 1 >= len(args):
                raise Usage("--%s needs a value" % key)
            val = args[i + 1]
            i += 1
        i += 1
        if key == "json":
            try:
                extra = json.loads(val)
            except ValueError as exc:
                raise Usage("--json is not valid JSON: %s" % exc)
            if not isinstance(extra, dict):
                raise Usage("--json must be an object")
            for k, v in extra.items():
                if not isinstance(v, (str, int, float, bool)) or v is None:
                    raise Usage("--json field %r must be text, a number or true/false" % k)
                if k in fields:
                    raise Usage("--%s given twice" % k)
                fields[k] = v
        elif key in fields:
            raise Usage("--%s given twice" % key)
        else:
            fields[key] = val
    return fields, flags


def next_id(root, prefix):
    path = os.path.join(root, ".state", "counters.json")
    with Lock(root, "counters"):
        try:
            counters = json.load(open(path, encoding="utf-8"))
        except (OSError, ValueError):
            counters = {}
        if prefix not in counters:     # a new or lost counter: continue after the highest id in use
            top = 0
            for rec in read_events(root):
                m = re.fullmatch(re.escape(prefix) + r"-(\d+)", str(rec.get("id", "")))
                if m:
                    top = max(top, int(m.group(1)))
            counters[prefix] = top
        counters[prefix] += 1
        atomic_write(path, json.dumps(counters, indent=2, sort_keys=True) + "\n")
    return "%s-%d" % (prefix, counters[prefix])


def cmd_add(args):
    if not args or args[0].startswith("-"):
        raise Usage("usage: record add KIND --field VALUE ...  (`record kinds` lists the kinds)")
    kind, rest = args[0], args[1:]
    spec = kinds().get(kind)
    if not spec:
        raise Usage("unknown kind %r; `record kinds` lists them" % kind)
    fields, flags = parse_fields(rest)
    ctx = context()
    for flag, key in OVERRIDES.items():
        if flag in fields:
            ctx[key] = fields.pop(flag) or None
    allowed = set(spec["required"]) | set(spec["optional"])
    unknown = sorted(set(fields) - allowed)
    if unknown:
        raise Usage("%s has no field %s; its fields: %s" % (kind, ", ".join(unknown),
                                                          ", ".join(spec["required"] + spec["optional"])))
    missing = [f for f in spec["required"] if not str(fields.get(f, "")).strip()]
    if missing:
        raise Usage("%s needs %s (`record schema %s`)" % (kind, ", ".join("--" + f for f in missing), kind))
    for field, allowed_values in spec.get("values", {}).items():
        if field in fields and fields[field] not in allowed_values:
            raise Usage("--%s must be one of %s" % (field, ", ".join(allowed_values)))
    if "copy" in flags and kind != "evidence":
        raise Usage("--copy is only for evidence")
    if "copy" in flags and not fields.get("path"):
        raise Usage("--copy needs --path")
    if kind == "evidence" and fields.get("path"):
        p = os.path.abspath(os.path.expanduser(str(fields["path"])))
        if not os.path.isfile(p):
            raise Usage("--path is not a file: %s" % p)
        fields["path"] = p
    root = need_root()
    if not root:
        return 0
    if fields.get("replaces"):
        check_replaces(root, kind, fields["replaces"])
    rid = next_id(root, spec["prefix"])
    if kind == "evidence" and fields.get("path"):
        dest = None
        if "copy" in flags:
            day = now_local()
            dest = os.path.join(root, "evidence", day.strftime("%Y"), day.strftime("%m"),
                                "%s_%s" % (rid, os.path.basename(fields["path"])))
        fields["sha256"], fields["bytes"] = copy_hashed(fields["path"], dest)
        if dest:
            fields["copy_path"] = os.path.relpath(dest, root)
    redactions = 0
    for key, value in list(fields.items()):
        if isinstance(value, str) and key not in ("path", "copy_path", "sha256"):
            fields[key], n = redact(value)
            redactions += n
    rec = {"id": rid, "kind": kind, **ctx, **fields}
    if redactions:
        rec["redacted"] = redactions
    day = parse_ts(rec["ts"])
    path = os.path.join(root, "events", day.strftime("%Y"), day.strftime("%m") + ".jsonl")
    with Lock(root, "events"):
        if fields.get("replaces"):
            try:
                check_replaces(root, kind, fields["replaces"])    # again, under the lock: one replacement only
            except Usage:
                if fields.get("copy_path"):
                    os.remove(os.path.join(root, fields["copy_path"]))   # no record, so no orphan copy
                raise
        append_durable(path, json.dumps(rec, ensure_ascii=False) + "\n")
    print(rid)
    if redactions:
        print("record: %d secret value(s) were replaced with [redacted]" % redactions, file=sys.stderr)
    return 0


# ---------------------------------------------------------------- query

def open_text(path):
    return gzip.open(path, "rt", encoding="utf-8") if path.endswith(".gz") else open(path, encoding="utf-8")


def event_files(root):
    """(path, year, month) for every event month. An archived month whose live file still exists
    (an archive stopped before it removed the source) is read from the live file only."""
    live, archived = {}, {}
    for base, store in ((os.path.join(root, "events"), live), (os.path.join(root, "archive", "events"), archived)):
        if not os.path.isdir(base):
            continue
        for year in sorted(os.listdir(base)):
            ydir = os.path.join(base, year)
            if not (os.path.isdir(ydir) and year.isdigit()):
                continue
            for name in sorted(os.listdir(ydir)):
                m = re.fullmatch(r"(\d{2})\.jsonl(\.gz)?", name)
                if m and bool(m.group(2)) == (store is archived):
                    store[(int(year), int(m.group(1)))] = os.path.join(ydir, name)
    out = [(p, y, mo) for (y, mo), p in live.items()]
    out += [(p, y, mo) for (y, mo), p in archived.items() if (y, mo) not in live]
    return sorted(out, key=lambda x: (x[1], x[2]))


def read_events(root, since=None, until=None):
    for path, year, month in event_files(root):
        first = dt.datetime(year, month, 1).astimezone()
        last = (dt.datetime(year + (month == 12), month % 12 + 1, 1).astimezone())
        if (since and last <= since) or (until and first > until):
            continue
        try:
            fh = open_text(path)
        except FileNotFoundError:        # an archive moved this month just now: read its .gz
            gz = os.path.join(root, "archive", os.path.relpath(path, root) + ".gz")
            if not os.path.exists(gz):
                continue
            fh = open_text(gz)
        with fh:
            for line in fh:
                try:
                    rec = json.loads(line)
                except ValueError:
                    continue
                if isinstance(rec, dict):
                    yield rec


def opts(args, flags, bools=()):
    out, i = {}, 0
    pos = []
    while i < len(args):
        tok = args[i]
        if tok in bools:
            out[tok[2:].replace("-", "_")] = True
            i += 1
        elif tok in flags:
            if i + 1 >= len(args):
                raise Usage("%s needs a value" % tok)
            out[tok[2:].replace("-", "_")] = args[i + 1]
            i += 2
        elif tok.startswith("--"):
            raise Usage("unknown option %s" % tok)
        else:
            pos.append(tok)
            i += 1
    return out, pos


def limit_of(o):
    try:
        n = int(o.get("limit", 0))
    except ValueError:
        raise Usage("--limit must be a number")
    if n < 0:
        raise Usage("--limit must be 0 or more")
    return n


def summary_of(rec):
    for key in ("what", "claim", "text", "change", "task", "preset", "path"):
        if rec.get(key):
            text = str(rec[key])
            extra = rec.get("why") or rec.get("result") or rec.get("status") or ""
            return text + (" — " + str(extra) if extra else "")
    return ""


def cmd_query(args):
    o, pos = opts(args, ("--kind", "--id", "--session", "--run", "--feature", "--repo", "--since",
                         "--until", "--grep", "--limit"), ("--all", "--json"))
    if pos:
        raise Usage("record query takes no positional arguments (got %s)" % " ".join(pos))
    if o.get("kind") and o["kind"] not in kinds():
        raise Usage("unknown kind %r" % o["kind"])
    since = parse_day(o["since"], "--since") if o.get("since") else None
    until = parse_day(o["until"], "--until", end=True) if o.get("until") else None
    limit = limit_of(o)
    root = need_root()
    if not root:
        return 0
    records = list(read_events(root, since, until) if not o.get("id") else read_events(root))
    replaced_by = {r["replaces"]: r.get("id") for r in records if r.get("replaces")}
    show_all = o.get("all") or o.get("id")       # asking for one id always shows it
    repo = os.path.abspath(os.path.expanduser(o["repo"])) if o.get("repo") else None
    out = []
    for r in records:
        t = parse_ts(r.get("ts"))
        if not show_all and r.get("id") in replaced_by:
            continue
        if o.get("kind") and r.get("kind") != o["kind"]:
            continue
        if o.get("id") and r.get("id") != o["id"]:
            continue
        if o.get("session") and not str(r.get("session_id") or "").startswith(o["session"]):
            continue
        if o.get("run") and r.get("run_id") != o["run"]:
            continue
        if o.get("feature") and r.get("feature") != o["feature"]:
            continue
        if repo and repo not in (r.get("repo"), r.get("worktree")):
            continue
        if (since and (t is None or t < since)) or (until and (t is None or t > until)):
            continue
        if o.get("grep") and o["grep"].lower() not in json.dumps(r, ensure_ascii=False).lower():
            continue
        out.append(r)
    if limit:
        out = out[-limit:]
    for r in out:
        later = replaced_by.get(r.get("id"))
        if o.get("json"):
            print(json.dumps(dict(r, replaced_by=later) if later else r, ensure_ascii=False))
        else:
            t = parse_ts(r.get("ts"))
            print("%-8s %s  %-9s %s%s%s" % (r.get("id"), t.strftime("%Y-%m-%d %H:%M") if t else "?",
                                           r.get("kind"), summary_of(r),
                                           "  [replaces %s]" % r["replaces"] if r.get("replaces") else "",
                                           "  [replaced by %s]" % later if later else ""))
    return 0


# ---------------------------------------------------------------- where / status / init

def cmd_where(args):
    o, pos = opts(args, (), ("--json",))
    if pos:
        raise Usage("usage: record where [--json]")
    root = record_root()
    ctx = context()
    info = {"root": root, "configured": bool(root), "env_file": env_file(),
            "events_file": os.path.join(root, "events", now_local().strftime("%Y"),
                                        now_local().strftime("%m") + ".jsonl") if root else None,
            "sessions": os.path.join(root, "sessions") if root else None,
            **{k: ctx[k] for k in CONTEXT_KEYS if k != "ts"}}
    if o.get("json"):
        print(json.dumps(info, indent=2, ensure_ascii=False))
    else:
        for k, v in info.items():
            print("%-12s %s" % (k, v if v is not None else "-"))
    return 0


def write_env_root(path):
    file = env_file()
    lines = open(file, encoding="utf-8").read().splitlines() if os.path.exists(file) else []
    new = "EUREKA_RECORD_ROOT=%s" % path
    for i, line in enumerate(lines):
        if re.match(r"\s*EUREKA_RECORD_ROOT=", line):
            lines[i] = new
            break
    else:
        lines += ["", "# The folder that keeps all eureka records (sessions, evidence, decisions).", new]
    atomic_write(file, "\n".join(lines).rstrip("\n") + "\n")
    os.chmod(file, 0o600)


def cmd_init(args):
    o, pos = opts(args, ("--root",))
    if pos:
        raise Usage("usage: record init [--root PATH]")
    if o.get("root"):
        root = os.path.abspath(os.path.expanduser(o["root"]))
        current = record_root()
        if os.environ.get("EUREKA_RECORD_ROOT") and current != root:
            raise Usage("EUREKA_RECORD_ROOT is set in the environment to %s; unset it first" % current)
        make_layout(root)
        write_env_root(root)
    else:
        root = record_root()
        if not root:                     # nothing set yet: the default folder
            root = os.path.abspath(os.path.expanduser(DEFAULT_ROOT))
            make_layout(root)
            write_env_root(root)
        else:
            make_layout(root)
    print(json.dumps({"root": root, "env_file": env_file(), "layout": list(LAYOUT)}, ensure_ascii=False))
    return 0


def load_index(root):
    out = {}
    path = os.path.join(root, "sessions", "index.jsonl")
    try:
        for line in open(path, encoding="utf-8"):
            try:
                rec = json.loads(line)
            except ValueError:
                continue
            if isinstance(rec, dict) and rec.get("session_id"):
                out[rec["session_id"]] = rec
    except OSError:
        pass
    return out


def save_index(root, index):
    rows = sorted(index.values(), key=lambda r: (r.get("first") or "", r["session_id"]))
    atomic_write(os.path.join(root, "sessions", "index.jsonl"),
                 "".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows))


def cmd_status(args):
    o, pos = opts(args, (), ("--json",))
    if pos:
        raise Usage("usage: record status [--json]")
    root = record_root()
    info = {"root": root, "configured": bool(root)}
    if root and os.path.isdir(root):
        index = load_index(root)
        counts = {}
        for r in read_events(root):
            counts[r.get("kind")] = counts.get(r.get("kind"), 0) + 1
        state = load_sync_state(root)
        log = os.path.join(root, ".state", "sync.log")
        errors = open(log, encoding="utf-8").read().splitlines()[-5:] if os.path.exists(log) else []
        info.update({"sessions": len(index), "messages": sum(r.get("messages", 0) for r in index.values()),
                     "records": counts, "transcripts_seen": len(state.get("transcripts", {})),
                     "last_sync": state.get("last_sync"), "recent_errors": errors})
    if o.get("json"):
        print(json.dumps(info, indent=2, ensure_ascii=False))
    else:
        for k, v in info.items():
            print("%-17s %s" % (k, json.dumps(v, ensure_ascii=False) if isinstance(v, (dict, list)) else v))
    return 0


# ---------------------------------------------------------------- sessions: reading transcripts

def claude_dirs():
    raw = os.environ.get("EUREKA_RECORD_CLAUDE_DIRS")
    dirs = raw.split(":") if raw else [os.environ.get("CLAUDE_CONFIG_DIR"), "~/.claude-personal", "~/.claude"]
    seen, out = set(), []
    for d in dirs:
        if not d:
            continue
        d = os.path.expanduser(d)
        real = os.path.realpath(d)
        if real not in seen and os.path.isdir(os.path.join(d, "projects")):
            seen.add(real)
            out.append(d)
    return out


def transcripts():
    """(path, profile) for every main-session transcript (subagent files are skipped)."""
    out = []
    for d in claude_dirs():
        proj = os.path.join(d, "projects")
        for folder in sorted(os.listdir(proj)):
            fdir = os.path.join(proj, folder)
            if not os.path.isdir(fdir):
                continue
            for name in sorted(os.listdir(fdir)):
                if UUID_FILE.match(name):
                    out.append((os.path.join(fdir, name), os.path.basename(d.rstrip("/"))))
    return out


def profile_of(path):
    real = os.path.realpath(path)
    for d in claude_dirs():
        if real.startswith(os.path.realpath(os.path.join(d, "projects")) + os.sep):
            return os.path.basename(d.rstrip("/"))
    return None


def strip_reminders(text):
    return re.sub(r"<system-reminder>.*?</system-reminder>", "", text, flags=re.S).strip()


def text_blocks(content, images=False):
    if isinstance(content, str):
        return content
    if not isinstance(content, list):
        return ""
    parts = []
    for c in content:
        if not isinstance(c, dict):
            continue
        if c.get("type") == "text" and isinstance(c.get("text"), str):
            parts.append(c["text"])
        elif images and c.get("type") == "image":
            parts.append("[image]")
    return "\n\n".join(p for p in parts if p.strip())


def slash_command(text):
    cmd = re.search(r"<command-name>([^<]+)</command-name>", text)
    if not cmd:
        return None
    args = re.search(r"<command-args>(.*?)</command-args>", text, re.S)
    name = cmd.group(1).strip()
    return (("/" if not name.startswith("/") else "") + name + " " + (args.group(1).strip() if args else "")).strip()


def message_of(o):
    """One transcript line → (role, text, source) for the conversation, or None.
    role is "user" or "ai"; source is "prompt" or "queued" (a prompt typed while the AI worked)."""
    t = o.get("type")
    if o.get("isSidechain"):
        return None
    if t == "attachment":
        a = o.get("attachment") or {}
        origin = a.get("origin") if isinstance(a.get("origin"), dict) else {}
        if a.get("type") == "queued_command" and origin.get("kind") == "human" \
                and isinstance(a.get("prompt"), (str, list)):
            text = strip_reminders(text_blocks(a["prompt"], images=True))
            return ("user", text, "queued") if text and not text.startswith(WRAPPER_TAGS) else None
        return None
    content = (o.get("message") or {}).get("content")
    if t == "assistant":
        text = text_blocks(content).strip()
        return ("ai", text, "prompt") if text else None
    if t != "user" or o.get("isCompactSummary"):
        return None
    if isinstance(content, list) and any(isinstance(c, dict) and c.get("type") == "tool_result" for c in content):
        return None
    origin = o.get("origin")
    kind = origin.get("kind") if isinstance(origin, dict) else origin
    raw = strip_reminders(text_blocks(content, images=True))
    if kind is not None and kind != "human":
        return None                      # task notifications, messages from other sessions
    cmd = slash_command(raw) if raw.lstrip().startswith("<command-") else None
    if cmd:
        return ("user", cmd, "prompt")
    if kind is None and o.get("isMeta"):
        return None
    if not raw or raw.startswith(WRAPPER_TAGS) or raw.startswith("<command-") \
            or raw.startswith("This session is being continued from a previous conversation"):
        return None
    return ("user", raw, "prompt")


def slug_of(text, words=6):
    w = re.findall(r"[A-Za-z0-9]+", text or "")
    return "-".join(w[:words]).lower()[:60] or "session"


def load_sync_state(root):
    try:
        state = json.load(open(os.path.join(root, ".state", "sync.json"), encoding="utf-8"))
        return state if isinstance(state, dict) else {}
    except (OSError, ValueError):
        return {}


def save_sync_state(root, state):
    atomic_write(os.path.join(root, ".state", "sync.json"), json.dumps(state, indent=1, sort_keys=True) + "\n")


def log_error(root, msg=None):
    """Append one line to .state/sync.log (when msg is given) and keep the log under 200 lines."""
    try:
        path = os.path.join(root, ".state", "sync.log")
        if msg:
            with open(path, "a", encoding="utf-8") as fh:
                fh.write("%s %s\n" % (iso(now_local()), msg))
        if os.path.exists(path) and os.path.getsize(path) > 40000:
            lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
            atomic_write(path, "\n".join(lines[-100:]) + "\n")
    except OSError:
        pass


def labels():
    return env_value("EUREKA_RECORD_USER_LABEL", "User"), env_value("EUREKA_RECORD_AI_LABEL", "Claude")


def sync_transcript(root, path, state, index, include_headless, force=False):
    """Copy the new conversation lines of one transcript. Returns the number of messages added.
    Order: read, append the new messages to the session file (fsync), and only then update the
    in-memory state and index, which the caller saves. A crash after the append is safe because
    every message id already in the file is skipped on the next run."""
    real = os.path.realpath(path)
    try:
        st = os.stat(real)
    except OSError:
        return 0
    entries = state.setdefault("transcripts", {})
    old = entries.get(real) or {}
    was_headless = bool(old.get("headless"))
    unchanged = old.get("size") == st.st_size and old.get("mtime") == st.st_mtime and old.get("inode") == st.st_ino
    if unchanged and not force and not (was_headless and include_headless):
        return 0
    m = UUID_FILE.match(os.path.basename(real))
    sid = m.group(1) if m else os.path.splitext(os.path.basename(real))[0]
    offset = old.get("offset", 0)
    meta = dict(old.get("meta") or {})
    found = []
    with open(real, "rb") as fh:
        if force or offset > st.st_size or old.get("inode") != st.st_ino \
                or (offset and head_hash(fh, offset) != old.get("head")) or (was_headless and include_headless):
            offset = 0                   # rewritten, replaced or newly included: read it all; ids stop duplicates
            meta = {}
        fh.seek(offset)
        while True:
            start = fh.tell()
            line = fh.readline()
            if not line:
                break
            if not line.endswith(b"\n"):
                fh.seek(start)          # a line still being written: next time
                break
            try:
                o = json.loads(line)
            except ValueError:
                continue
            if not isinstance(o, dict):
                continue
            typ = o.get("type")
            if typ == "custom-title" and isinstance(o.get("customTitle"), str) and o["customTitle"]:
                meta["custom_title"] = redact(o["customTitle"])[0]
            elif typ == "ai-title" and isinstance(o.get("aiTitle"), str) and o["aiTitle"]:
                meta["ai_title"] = redact(o["aiTitle"])[0]
            for key, src in (("entrypoint", "entrypoint"), ("cwd", "cwd"), ("branch", "gitBranch")):
                if isinstance(o.get(src), str) and o[src]:
                    meta[key] = o[src]
            try:
                msg = message_of(o)
            except (AttributeError, TypeError):
                msg = None
            if msg:
                att = o.get("attachment") if isinstance(o.get("attachment"), dict) else {}
                when = parse_ts(o.get("timestamp") or att.get("timestamp"))
                uid = o.get("uuid") or att.get("source_uuid")
                if when and uid:
                    found.append((when, uid) + msg)
        new_offset = fh.tell()
        head = head_hash(fh, new_offset)
    headless = str(meta.get("entrypoint") or "").startswith("sdk")
    entry = {"offset": new_offset, "size": st.st_size, "mtime": st.st_mtime, "inode": st.st_ino,
             "head": head, "session": sid, "meta": meta}
    if headless and not include_headless:
        entry["headless"] = True
        entries[real] = entry
        return 0
    if was_headless and not headless and offset:
        # a headless session resumed interactively: copy it from the start
        entries.pop(real, None)
        return sync_transcript(root, path, state, index, include_headless, force=True)
    row = dict(index.get(sid) or {})
    if not found and not row:
        entries[real] = entry
        return 0
    title = meta.get("custom_title") or meta.get("ai_title") or row.get("title")
    title = redact(title)[0] if title else None
    user_label, ai_label = labels()
    file = None
    if row.get("file"):
        rel = row["file"]
        live_rel = rel[len("archive" + os.sep):] if rel.startswith("archive" + os.sep) else rel
        live_rel = live_rel[:-3] if live_rel.endswith(".gz") else live_rel
        for cand in (os.path.join(root, live_rel), os.path.join(root, "archive", live_rel + ".gz")):
            if os.path.exists(cand):
                file = cand
                break
    else:
        # A crash may have left a file for this session without its index row: reuse it.
        hits = sorted(glob.glob(os.path.join(root, "sessions", "*", "*", "*_%s_*.md" % sid[:8])))
        hits = [h for h in hits if ".digest" not in os.path.basename(h) and sid in open(h, encoding="utf-8", errors="replace").read(400)]
        if hits:
            file = hits[0]
        else:
            first = found[0][0]
            first_user = redact(next((x[3] for x in found if x[2] == "user"), ""))[0]
            name = "%s_%s_%s.md" % (first.strftime("%Y-%m-%d"), sid[:8], slug_of(title or first_user))
            file = os.path.join(root, "sessions", first.strftime("%Y"), first.strftime("%m"), name)
        row["file"] = os.path.relpath(file, root)
    known = set()
    if file and os.path.exists(file):
        with open_text(file) as fh:
            known = set(ID_COMMENT.findall(fh.read()))
    file = file or os.path.join(root, row["file"])
    chunks, added, last_role = [], 0, row.get("last_role")
    for when, uid, role, text, _source in found:
        row["first"] = min(row.get("first") or iso(when), iso(when))
        row["last"] = max(row.get("last") or iso(when), iso(when))
        if uid in known:
            continue
        known.add(uid)
        text, _n = redact(text)
        stamp = when.strftime("%Y-%m-%d %H:%M")
        if role == "ai" and last_role == "ai":
            chunks.append("<!-- id:%s -->\n%s\n" % (uid, text))
        else:
            chunks.append("---\n**%s** · %s <!-- id:%s -->\n\n%s\n" % (user_label if role == "user" else ai_label,
                                                                   stamp, uid, text))
        last_role = role
        added += 1
    if chunks:
        if file.endswith(".gz") or row["file"].startswith("archive" + os.sep):
            file = reconcile_file(root, row) or os.path.join(root, row["file"])   # resumed: bring it back
        if not os.path.exists(file):
            first_text = redact(next((x[3] for x in found), ""))[0]
            chunks.insert(0, "# %s\n\nSession `%s` · %s · started %s\n\n" % (
                title or slug_of(first_text).replace("-", " "), sid, meta.get("cwd") or "?",
                found[0][0].strftime("%Y-%m-%d %H:%M %Z")))
        append_durable(file, "\n".join(chunks) + "\n")
    row.update({"session_id": sid, "title": title or row.get("title") or slug_of(redact(
        next((x[3] for x in found if x[2] == "user"), ""))[0]).replace("-", " "),
        "profile": profile_of(real) or row.get("profile"), "cwd": meta.get("cwd") or row.get("cwd"),
        "branch": meta.get("branch") or row.get("branch"), "entrypoint": meta.get("entrypoint"),
        "messages": len(known), "last_role": last_role})
    if headless:
        row["headless"] = True
    row["transcripts"] = sorted(set(row.get("transcripts", [])) | {real})
    entries[real] = entry
    index[sid] = row
    return added


def cmd_session_sync(args):
    o, pos = opts(args, ("--transcript", "--session"), ("--all", "--include-headless", "--quiet", "--force"))
    if pos or sum(bool(o.get(k)) for k in ("transcript", "session", "all")) != 1:
        raise Usage("usage: record session-sync (--transcript FILE | --session ID | --all) "
                    "[--include-headless] [--force] [--quiet]")
    root = need_root(quiet=o.get("quiet"))
    if not root:
        return 0
    include = o.get("include_headless") or env_value("EUREKA_RECORD_INCLUDE_HEADLESS") == "1"
    if o.get("transcript"):
        p = os.path.abspath(os.path.expanduser(o["transcript"]))
        if not os.path.isfile(p):
            raise Fail("transcript not found: %s" % p)
        paths = [p]
    elif o.get("session"):
        paths = [p for p, _ in transcripts() if os.path.basename(p).startswith(o["session"])]
        if not paths:
            raise Fail("no transcript for session %s" % o["session"])
    else:
        paths = [p for p, _ in transcripts()]
    added = sessions = errors = 0
    with Lock(root, "sync", wait=60):
        state = load_sync_state(root)
        index = load_index(root)
        before_state = json.dumps(state, sort_keys=True)
        before_index = json.dumps(index, sort_keys=True)
        for p in paths:
            try:
                n = sync_transcript(root, p, state, index, include, force=o.get("force"))
            except Exception as exc:     # one bad transcript must not stop the others
                errors += 1
                log_error(root, "%s: %s: %s" % (p, type(exc).__name__, exc))
                continue
            if n:
                added += n
                sessions += 1
        if o.get("all"):                 # forget transcripts that Claude Code deleted
            for gone in [k for k in state.get("transcripts", {}) if not os.path.exists(k)]:
                del state["transcripts"][gone]
        if json.dumps(index, sort_keys=True) != before_index:
            save_index(root, index)
        if json.dumps(state, sort_keys=True) != before_state:
            state["last_sync"] = iso(now_local())
            save_sync_state(root, state)
    if not o.get("quiet"):
        print(json.dumps({"transcripts": len(paths), "sessions_changed": sessions, "messages_added": added,
                          "errors": errors}))
    return 1 if errors else 0          # --quiet hides the output, never the failure


def cmd_hook(args):
    """Stop / SessionEnd: copy this session. SessionStart: sweep every transcript. Never blocks."""
    try:
        payload = json.load(sys.stdin)
    except ValueError:
        return 0
    if not isinstance(payload, dict) or env_value("EUREKA_RECORD") == "0":
        return 0
    root = record_root()
    if not root or not os.path.isdir(os.path.join(root, ".state")):
        return 0
    event = payload.get("hook_event_name")
    if event in ("Stop", "SessionEnd") and isinstance(payload.get("transcript_path"), str):
        sync_args = ["session-sync", "--transcript", payload["transcript_path"], "--quiet"]
    elif event == "SessionStart":
        sync_args = ["session-sync", "--all", "--quiet"]
    else:
        return 0
    if os.environ.get("EUREKA_RECORD_HOOK_FOREGROUND") == "1":
        main(sync_args)
        return 0
    try:
        log_error(root)                  # keep the log short
        log = open(os.path.join(root, ".state", "sync.log"), "a")
        subprocess.Popen([sys.executable, os.path.realpath(__file__)] + sync_args, stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=log, start_new_session=True, close_fds=True)
    except OSError:
        pass
    return 0


# ---------------------------------------------------------------- sessions: reading the copies

def session_rows(root, since=None, grep=None):
    rows = []
    for r in load_index(root).values():
        t = parse_ts(r.get("last"))
        if since and (t is None or t < since):
            continue
        if grep and grep.lower() not in json.dumps(r, ensure_ascii=False).lower():
            continue
        rows.append(r)
    return sorted(rows, key=lambda r: r.get("last") or "")


def cmd_sessions(args):
    o, pos = opts(args, ("--since", "--grep", "--limit"), ("--json", "--include-headless"))
    if pos:
        raise Usage("usage: record sessions [--since DATE] [--grep TEXT] [--limit N] [--json]")
    root = need_root()
    if not root:
        return 0
    since = parse_day(o["since"], "--since") if o.get("since") else None
    rows = session_rows(root, since, o.get("grep"))
    limit = limit_of(o)
    if limit:
        rows = rows[-limit:]
    for r in rows:
        if o.get("json"):
            print(json.dumps(r, ensure_ascii=False))
        else:
            t = parse_ts(r.get("last"))
            print("%s  %s  %4d msgs  %s  (%s)" % (r["session_id"][:8], t.strftime("%Y-%m-%d %H:%M") if t else "?",
                                                r.get("messages", 0), r.get("title"), r.get("file")))
    return 0


_MSG_HEAD = re.compile(r"^---\n\*\*(.+?)\*\* · (\d{4}-\d{2}-\d{2} \d{2}:\d{2})"
                       r"(?: <!-- id:([0-9a-f-]{36}) -->| \(continued\))\n", re.M)
_CHUNK_ID = re.compile(r"^<!-- id:([0-9a-f-]{36}) -->$", re.M)
_POINTER = re.compile(r"`[0-9a-f]{7,40}`|`~?/?[\w.-]+/[^`\s]+`|`[\w.-]+\.\w{1,5}`|(?:^|\s)~?/[\w.-]+/\S+"
                      r"|\b[A-Z][A-Z0-9]+-\d+\b|https?://\S+|#\d+\b"
                      r"|\b(?:deci[ds]|agree|chose|choos|approv|reject|commit|merg|push|publish|deploy"
                      r"|revert|delet|renam)\w*", re.I)


def split_session(text):
    """The head, then (label, 'YYYY-MM-DD HH:MM', chunk, body, line) per message. An AI reply that
    continues the one before it has no head of its own, so it stays in that message."""
    heads = list(_MSG_HEAD.finditer(text))
    if not heads:
        return text, []
    msgs = []
    for i, m in enumerate(heads):
        end = heads[i + 1].start() if i + 1 < len(heads) else len(text)
        chunk = text[m.start():end]
        body = _CHUNK_ID.sub("", text[m.end():end]).strip()
        msgs.append((m.group(1), m.group(2), chunk, body, text.count("\n", 0, m.start()) + 2))
    return text[:heads[0].start()], msgs


def cut_after_id(text, mid):
    """The head, then the text after the chunk that holds message id `mid` (None: id not found).
    A cut inside a long AI reply keeps the rest of that reply under a '(continued)' head."""
    pos = text.find("<!-- id:%s -->" % mid)
    if pos < 0:
        return None
    nxt = [m.start() for m in _MSG_HEAD.finditer(text, pos)] + [m.start() for m in _CHUNK_ID.finditer(text, pos + 1)]
    nxt = [n for n in nxt if n > pos]
    head = text[:_MSG_HEAD.search(text).start()] if _MSG_HEAD.search(text) else text
    if not nxt:
        return head, ""
    at = min(nxt)
    rest = text[at:]
    if not rest.startswith("---\n**"):                   # the cut fell inside an AI reply
        owners = list(_MSG_HEAD.finditer(text, 0, at))
        label, when = (owners[-1].group(1), owners[-1].group(2)) if owners else (labels()[1], "0000-00-00 00:00")
        rest = "---\n**%s** · %s (continued)\n\n" % (label, when) + rest
    return head, rest


def view_session(text, role=None, since=None, outline=False, upto=None, note_from=None):
    """since: an aware time (keep a message whose head, or the head after it, is at or after that
    minute); upto: a message id (keep only what comes after it)."""
    note = []
    if upto:
        head, rest = cut_after_id(text, upto)
        skipped = len(_MSG_HEAD.findall(text)) - len(_MSG_HEAD.findall(rest)) + rest.startswith("---\n**") * (
            " (continued)\n" in rest.split("\n\n", 1)[0] + "\n")
        _h, msgs = split_session(head + rest)
        def line_in(c, n):        # (line N) counts in the session file, not in the cut text
            m = re.search(r"<!-- id:([0-9a-f-]{36}) -->", c)
            pos = text.find(m.group(0)) if m else -1
            return text.count("\n", 0, pos) + 1 if pos >= 0 else n
        msgs = [(l, w, c, b, line_in(c, n)) for l, w, c, b, n in msgs]
        note.append("after message %s%s: %d earlier messages left out" % (upto, note_from or "", skipped))
    else:
        head, msgs = split_session(text)
    users, ais = labels()
    if since:
        floor = since.replace(second=0, microsecond=0)
        times = [parse_ts(w.replace(" ", "T")) for _l, w, _c, _b, _n in msgs]
        # a reply with later chunks (no time of their own) may run past the cut: keep it when the
        # next head is at or after the cut, or when it is the last message
        keep_i = [i for i in range(len(msgs)) if times[i] is None or times[i] >= floor
                  or (_CHUNK_ID.search(msgs[i][2]) and (i + 1 == len(msgs) or times[i + 1] is None
                                                       or times[i + 1] >= floor))]
        note.append("from %s%s: %d earlier messages left out" % (iso(floor), note_from or "", len(msgs) - len(keep_i)))
        msgs = [msgs[i] for i in keep_i]
    other = sorted({m[0] for m in msgs} - {users, ais})
    if role:
        want = users if role == "user" else ais
        msgs = [m for m in msgs if m[0] in (want, *other)]
        note.append("only the %s's messages" % ("user" if role == "user" else "AI"))
    if other:
        note.append("kept in every view, label not current: %s" % ", ".join(other))
    out = [head.rstrip("\n") + "\n"]
    if note and not outline:
        ids = re.findall(r"<!-- id:([0-9a-f-]{36}) -->", text)
        note.append("last message id: %s" % (ids[-1] if ids else "none"))
    if note:
        out.append("<!-- view: %s -->\n" % "; ".join(note))
    if not outline:
        return "\n".join(out + [c if c.endswith("\n") else c + "\n" for _l, _w, c, _b, _n in msgs])
    out.append("")
    for n, (label, when, _c, body, line) in enumerate(msgs, 1):
        lines = [x.strip() for x in body.splitlines() if x.strip()]
        first = re.sub(r"\s+", " ", lines[0] if lines else "")[:110]
        out.append("%d. %s %s (line %d): %s" % (n, when, label, line, first))
        for k, x in enumerate(lines[1:], 1):
            if _POINTER.search(x) or k == len(lines) - 1:
                out.append("     | " + re.sub(r"\s+", " ", x)[:150])
    ids = re.findall(r"<!-- id:([0-9a-f-]{36}) -->", text)
    out.append("\n%d messages shown; last message id: %s" % (len(msgs), ids[-1] if ids else "none"))
    return "\n".join(out) + "\n"


def cmd_session(args):
    usage = ("usage: record session path [ID] [--digest] | record session show|outline [ID] "
             "[--role user|ai] [--since TIME|last-digest]")
    if not args or args[0] not in ("path", "show", "outline"):
        raise Usage(usage)
    if args[0] == "path":
        o, pos = opts(args[1:], (), ("--digest",))
    else:
        o, pos = opts(args[1:], ("--role", "--since"))
        if o.get("role") not in (None, "user", "ai"):
            raise Usage("--role is user or ai")
        if o.get("since") and o["since"] != "last-digest":
            parse_day(o["since"], "--since")
    if len(pos) > 1:
        raise Usage(usage)
    root = need_root()
    if not root:
        return 0
    sid = pos[0] if pos else os.environ.get("CLAUDE_CODE_SESSION_ID")
    if not sid:
        raise Usage("no session id: pass one, or run inside a Claude session")
    if any(os.path.basename(p).startswith(sid) for p, _ in transcripts()):
        if main(["session-sync", "--session", sid, "--quiet"]) != 0:
            row = next((r for k, r in load_index(root).items() if k.startswith(sid)), {})
            raise Fail("could not copy the latest messages of session %s (see %s); the copy may be "
                       "stale: %s" % (sid, os.path.join(root, ".state", "sync.log"),
                                      os.path.join(root, row["file"]) if row.get("file") else "no copy yet"))
    with Lock(root, "sync", wait=60):
        index = load_index(root)
        hits = [k for k in index if k.startswith(sid)]
        if len(hits) > 1:
            raise Usage("session id %s matches %d sessions; give more characters" % (sid, len(hits)))
        if not hits:
            raise Fail("no recorded session %s (headless sessions are skipped unless --include-headless)" % sid)
        row = index[hits[0]]
        before = json.dumps(row, sort_keys=True)
        live = reconcile_file(root, row)     # an archived session comes back to sessions/ first
        if json.dumps(row, sort_keys=True) != before:
            save_index(root, index)
    if not live:
        raise Fail("the file of session %s is missing: %s" % (sid, row.get("file")))
    if args[0] in ("show", "outline"):
        text = open(live, encoding="utf-8").read()
        if args[0] == "show" and not o:
            sys.stdout.write(text)
            return 0
        since = upto = note_from = None
        if o.get("since") == "last-digest":     # the newest digest of this session that still exists
            digs = [r for r in read_events(root) if r.get("kind") == "digest"
                    and r.get("of_session") == row.get("session_id") and r.get("path")
                    and os.path.exists(os.path.expanduser(r["path"]))]
            digs.sort(key=lambda r: parse_ts(r.get("ts")) or dt.datetime.min.replace(tzinfo=dt.timezone.utc))
            if digs:
                d = digs[-1]
                note_from = " (digest %s, %s)" % (d.get("id"), d.get("path"))
                if d.get("upto") and ("<!-- id:%s -->" % d["upto"]) in text:
                    upto = d["upto"]
                else:          # an older digest with no exact cut: show everything, lose nothing
                    note_from = None
                    sys.stderr.write("digest %s has no usable upto: showing the whole session\n" % d.get("id"))
        elif o.get("since"):
            since = parse_day(o["since"], "--since")
        sys.stdout.write(view_session(text, o.get("role"), since, args[0] == "outline", upto, note_from))
        return 0
    if o.get("digest"):                  # a new file each time: an earlier digest is never overwritten
        stem, n = re.sub(r"\.md$", "", live), 1
        path = stem + ".digest.md"
        while os.path.exists(path) or os.path.exists(os.path.join(root, "archive", os.path.relpath(path, root) + ".gz")):
            n += 1
            path = "%s.digest-%d.md" % (stem, n)
        print(path)
        return 0
    print(live)
    return 0


def session_files(root):
    """Session files to search: live ones, and archived ones whose live copy does not exist."""
    live = set()
    out = []
    base = os.path.join(root, "sessions")
    for dirpath, _dirs, names in os.walk(base):
        for name in sorted(names):
            if name.endswith(".md") and ".digest" not in name:
                p = os.path.join(dirpath, name)
                live.add(os.path.relpath(p, root))
                out.append(p)
    abase = os.path.join(root, "archive", "sessions")
    for dirpath, _dirs, names in os.walk(abase):
        for name in sorted(names):
            if name.endswith(".md.gz") and ".digest" not in name:
                p = os.path.join(dirpath, name)
                if os.path.relpath(p, os.path.join(root, "archive"))[:-3] not in live:
                    out.append(p)
    return out


def cmd_search(args):
    o, pos = opts(args, ("--since", "--limit"), ("--json",))
    if len(pos) != 1:
        raise Usage("usage: record search TEXT [--since DATE] [--limit N] [--json]")
    since = parse_day(o["since"], "--since") if o.get("since") else None
    limit = limit_of(o) or 50
    root = need_root()
    if not root:
        return 0
    needle = pos[0].lower()
    by_id = {}
    for r in load_index(root).values():
        by_id[r["session_id"][:8]] = r
    hits = []
    for path in session_files(root):
        m = re.search(r"_([0-9a-f]{8})_", os.path.basename(path))
        row = by_id.get(m.group(1)) if m else None
        row = row or {}
        t = parse_ts(row.get("last"))
        if since and t and t < since:
            continue
        stamp = None
        with open_text(path) as fh:
            for line in fh:
                mm = re.match(r"\*\*(.+?)\*\* · (\d{4}-\d{2}-\d{2} \d{2}:\d{2})", line)
                if mm:
                    stamp = "%s %s" % (mm.group(2), mm.group(1))
                    continue
                if needle in line.lower():
                    hits.append({"session": row.get("session_id"), "title": row.get("title"),
                                 "at": stamp, "file": path, "line": line.strip()[:300]})
    hits = hits[-limit:]
    for h in hits:
        if o.get("json"):
            print(json.dumps(h, ensure_ascii=False))
        else:
            print("%s  %s  [%s]\n    %s" % ((h["session"] or "?")[:8], h["at"], h["title"], h["line"]))
    return 0


# ---------------------------------------------------------------- archive

def gzip_verified(src, dest):
    """Write dest (.gz) from src, fsync it, and check it reads back the same. Leaves src in place.
    An existing dest with the same content is accepted; any other existing dest is refused."""
    data = open(src, "rb").read()
    if os.path.exists(dest):
        with gzip.open(dest, "rb") as fh:
            if fh.read() == data:
                return
        raise Fail("%s already exists with other content; nothing changed for %s" % (dest, src))
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    tmp = dest + ".tmp-%d" % os.getpid()
    try:
        with open(tmp, "wb") as raw:
            with gzip.GzipFile(fileobj=raw, mode="wb") as fh:
                fh.write(data)
            raw.flush()
            os.fsync(raw.fileno())
        with gzip.open(tmp, "rb") as fh:
            if fh.read() != data:
                raise Fail("the compressed copy of %s does not read back the same; nothing changed" % src)
        os.replace(tmp, dest)
    finally:
        if os.path.exists(tmp):
            os.remove(tmp)


def cmd_archive(args):
    o, pos = opts(args, ("--older-than", "--token"), ("--apply", "--json"))
    if pos or not o.get("older_than"):
        raise Usage("usage: record archive --older-than DAYS [--apply --token TOKEN]")
    try:
        days = int(o["older_than"])
    except ValueError:
        raise Usage("--older-than must be a number of days")
    if days < 1:
        raise Usage("--older-than must be 1 or more")
    if o.get("apply") and not o.get("token"):
        raise Usage("--apply needs the --token that the listing (without --apply) printed")
    root = need_root()
    if not root:
        return 0
    token_file = os.path.join(root, ".state", "archive-token.json")
    done = []
    with Lock(root, "sync", wait=60):
        plan = archive_plan(root, days)
        plan_hash = hashlib.sha1(json.dumps(plan).encode()).hexdigest()
        if not o.get("apply"):
            token = hashlib.sha1(("%s%s%s" % (time.time(), os.getpid(), plan_hash)).encode()).hexdigest()[:10]
            atomic_write(token_file, json.dumps({"token": token, "days": days, "at": time.time(),
                                                 "plan": plan_hash}) + "\n")
        else:
            try:
                saved = json.load(open(token_file, encoding="utf-8"))
            except (OSError, ValueError):
                saved = {}
            if saved.get("token") != o["token"] or saved.get("days") != days or time.time() - saved.get("at", 0) > 3600:
                raise Usage("the token does not match a listing of the last hour for --older-than %d; "
                            "list again without --apply" % days)
            if saved.get("plan") != plan_hash:
                raise Usage("the files to compress changed since the listing; list again without --apply "
                            "and show the new list")
            os.remove(token_file)
            with Lock(root, "events"):
                index = load_index(root)
                for what, sid, rel in plan:
                    dest = os.path.join("archive", rel) + ".gz"
                    try:
                        gzip_verified(os.path.join(root, rel), os.path.join(root, dest))
                    except (Fail, OSError) as exc:
                        log_error(root, "archive %s: %s" % (rel, exc))
                        print("record: could not archive %s: %s" % (rel, exc), file=sys.stderr)
                        continue
                    if what == "session":       # the index names the .gz before the live file goes
                        index[sid]["file"] = dest
                        index[sid]["archived"] = True
                        save_index(root, index)
                    os.remove(os.path.join(root, rel))
                    done.append((what, sid, rel))
    files = done if o.get("apply") else plan
    out = {"older_than_days": days, "applied": bool(o.get("apply")),
           "files": [{"what": w, "file": rel} for w, _s, rel in files]}
    if not o.get("apply"):
        out["token"] = token
    if o.get("json"):
        print(json.dumps(out, indent=2, ensure_ascii=False))
    else:
        print("%s %d file(s) older than %d days%s" % ("archived" if o.get("apply") else "would archive",
                                                     len(files), days, ":" if files else "."))
        for w, _s, rel in files:
            print("  %-8s %s" % (w, rel))
        if not o.get("apply") and plan:
            print("to compress them: record archive --older-than %d --apply --token %s" % (days, token))
    return 1 if o.get("apply") and len(done) < len(plan) else 0


def append_durable(path, text):
    """Append text and fsync it before returning, so a saved offset never points past lost text."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    text = text.encode("utf-8", "replace").decode("utf-8")   # a lone surrogate must not block the copy
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600, )
    with os.fdopen(fd, "a", encoding="utf-8", newline="") as fh:
        fh.write(text)
        fh.flush()
        os.fsync(fh.fileno())


def copy_hashed(src, dest):
    """Read src once: hash it, count it, and (when dest is given) copy it. Returns (sha256, bytes)."""
    h, size, out, tmp = hashlib.sha256(), 0, None, None
    if dest:
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        tmp = dest + ".tmp-%d" % os.getpid()
        out = os.fdopen(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "wb")
    try:
        with open(src, "rb") as fh:
            for chunk in iter(lambda: fh.read(1 << 20), b""):
                h.update(chunk)
                size += len(chunk)
                if out:
                    out.write(chunk)
        if out:
            out.flush()
            os.fsync(out.fileno())
            out.close()
            out = None
            os.replace(tmp, dest)
    finally:
        if out:
            out.close()
        if tmp and os.path.exists(tmp):
            os.remove(tmp)
    return h.hexdigest(), size


def check_replaces(root, kind, target):
    """--replaces must name one existing record of the same kind that nothing replaced yet."""
    if not re.fullmatch(r"[A-Z]{3}-\d+", str(target)):
        raise Usage("--replaces needs a record id such as DEC-3, got %r" % target)
    found, replaced_by = None, None
    for rec in read_events(root):
        if rec.get("id") == target:
            found = rec
        if rec.get("replaces") == target:
            replaced_by = rec.get("id")
    if not found:
        raise Usage("--replaces %s: no such record" % target)
    if found.get("kind") != kind:
        raise Usage("--replaces %s: it is a %s, not a %s" % (target, found.get("kind"), kind))
    if replaced_by:
        raise Usage("--replaces %s: %s already replaced it; replace %s instead" % (target, replaced_by, replaced_by))


def gunzip_to(gz, live):
    """Restore bytes exactly (text mode would turn \r\n into \n, and the compare would then fail)."""
    with gzip.open(gz, "rb") as src:
        data = src.read()
    os.makedirs(os.path.dirname(live), exist_ok=True)
    tmp = "%s.tmp-%d" % (live, os.getpid())
    with os.fdopen(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "wb") as fh:
        fh.write(data)
        fh.flush()
        os.fsync(fh.fileno())
    os.replace(tmp, live)


def reconcile_file(root, row):
    """Make row["file"] name a live, readable session file when one can be made. Repairs the states
    an interrupted archive can leave: the index names the .gz while the live file still exists, or
    the index names a live file that only exists as .gz. Brings an archived session (and its digest)
    back to sessions/ so new messages can be appended. Returns the live path, or None."""
    rel = row.get("file") or ""
    if not rel:
        return None
    if rel.startswith("archive" + os.sep):
        live_rel = rel[len("archive" + os.sep):]
        live_rel = live_rel[:-3] if live_rel.endswith(".gz") else live_rel
    else:
        live_rel = rel[:-3] if rel.endswith(".gz") else rel
    live = os.path.join(root, live_rel)
    gz = os.path.join(root, "archive", live_rel + ".gz")
    stem_rel = re.sub(r"\.md$", "", live_rel)
    pairs = [(gz, live)]
    for dgz in sorted(glob.glob(os.path.join(root, "archive", glob.escape(stem_rel) + ".digest*.md.gz"))):
        pairs.append((dgz, os.path.join(root, os.path.relpath(dgz, os.path.join(root, "archive"))[:-3])))
    for zipped, plain in pairs:
        if not os.path.exists(zipped):
            continue
        if not os.path.exists(plain):
            gunzip_to(zipped, plain)
        with gzip.open(zipped, "rb") as fh:
            same = fh.read() == open(plain, "rb").read()
        if not same:     # never delete data that exists nowhere else
            raise Fail("%s and %s differ; both are kept. Compare them and remove the one you do not "
                       "need by hand" % (plain, zipped))
        os.remove(zipped)        # the live file holds exactly what the .gz held
    row["file"] = live_rel
    row.pop("archived", None)
    return live if os.path.exists(live) else None


def head_hash(fh, n):
    """sha1 of the first n bytes: the part already copied. Any change in it means a rewrite."""
    fh.seek(0)
    h, left = hashlib.sha1(), n
    while left > 0:
        chunk = fh.read(min(left, 1 << 20))
        if not chunk:
            break
        h.update(chunk)
        left -= len(chunk)
    return h.hexdigest()


def archive_plan(root, days):
    cut = now_local() - dt.timedelta(days=days)
    plan = []
    for sid, row in sorted(load_index(root).items()):
        rel = row.get("file") or ""
        t = parse_ts(row.get("last"))
        if rel.startswith("archive" + os.sep) or not t or t >= cut or not os.path.exists(os.path.join(root, rel)):
            continue
        plan.append(("session", sid, rel))
    rows = {sid[:8]: row for sid, row in load_index(root).items()}
    for dirpath, dirs, names in os.walk(os.path.join(root, "sessions")):
        dirs.sort()                      # a stable order, so the plan hash is stable
        for name in sorted(names):
            m = re.search(r"_([0-9a-f]{8})_.*\.digest(?:-\d+)?\.md$", name)
            row = rows.get(m.group(1)) if m else None
            t = parse_ts((row or {}).get("last"))
            if row and t and t < cut:     # a digest goes with its session, also when an earlier run failed
                plan.append(("digest", row["session_id"], os.path.relpath(os.path.join(dirpath, name), root)))
    for path, year, month in event_files(root):
        if path.endswith(".gz"):
            continue
        month_end = dt.datetime(year + (month == 12), month % 12 + 1, 1).astimezone()
        if month_end < cut:
            plan.append(("events", None, os.path.relpath(path, root)))
    return plan


# ---------------------------------------------------------------- main

COMMANDS = {"init": cmd_init, "where": cmd_where, "status": cmd_status, "kinds": cmd_kinds,
            "schema": cmd_schema, "add": cmd_add, "query": cmd_query, "session-sync": cmd_session_sync,
            "sessions": cmd_sessions, "session": cmd_session, "search": cmd_search, "hook": cmd_hook,
            "archive": cmd_archive}


def main(argv):
    os.umask(0o077)                      # records are private: new files 600, new folders 700
    if not argv or argv[0] in ("-h", "--help", "help"):
        print(__doc__.strip())
        return 0 if argv else 2
    cmd = COMMANDS.get(argv[0])
    if not cmd:
        print("record: unknown command %r (record --help)" % argv[0], file=sys.stderr)
        return 2
    try:
        return cmd(argv[1:]) or 0
    except Usage as exc:
        print("record: %s" % exc, file=sys.stderr)
        return 2
    except Fail as exc:
        print("record: %s" % exc, file=sys.stderr)
        return 1
    except BrokenPipeError:
        return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
