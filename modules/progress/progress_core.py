"""
progress_core — the shared part of eureka live progress: paths, writing events, and turning a
run's events.jsonl into a state the CLI and the server both show.

Protocol: modules/progress/PROTOCOL.md. Standard library only, Python 3.9+ (the host has 3.9,
the Docker image has 3.12).
"""
import json
import os
import re
import time
from datetime import datetime, timezone

PROTOCOL_VERSION = 1
MAX_LINE = 3800          # stay under 4096 bytes so one O_APPEND write is atomic
LONG_TEXT = 500          # a string field longer than this moves to a blob file
SILENT_S = int(os.environ.get("EUREKA_PROGRESS_SILENT_S", "120"))
STALE_S = int(os.environ.get("EUREKA_PROGRESS_STALE_S", "1800"))
OVERDUE_FACTOR = 2.0
KEEP_LOGS = 50

RUN_STATUSES = ("done", "failed", "cancelled", "paused")
TASK_END_STATUSES = ("done", "failed", "skipped", "stuck")
ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,120}$")
TASK_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._/-]{0,200}$")


def root():
    return os.environ.get("EUREKA_PROGRESS_DIR") or os.path.join(
        os.path.expanduser("~"), ".claude", "eureka-progress")


def runs_dir():
    return os.path.join(root(), "runs")


def sessions_dir():
    return os.path.join(root(), "sessions")


def run_dir(run_id):
    if not ID_RE.match(run_id or ""):
        raise ValueError("bad run id: %r" % run_id)
    return os.path.join(runs_dir(), run_id)


def now_iso():
    t = time.time()
    return time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(t)) + ".%03dZ" % int((t % 1) * 1000)


def parse_ts(s):
    try:
        return datetime.fromisoformat(s.replace("Z", "+00:00")).timestamp()
    except (AttributeError, ValueError):
        return None


# ---------------------------------------------------------------- session binding

def bind_session(session_id, run_id):
    if not session_id:
        return
    os.makedirs(sessions_dir(), exist_ok=True)
    path = os.path.join(sessions_dir(), _safe(session_id) + ".json")
    tmp = path + ".tmp"
    with open(tmp, "w") as fh:
        json.dump({"run": run_id, "bound_at": now_iso()}, fh)
    os.replace(tmp, path)


def unbind_session(session_id, run_id=None):
    if not session_id:
        return
    base = os.path.join(sessions_dir(), _safe(session_id))
    if run_id and bound_run(session_id) != run_id:
        return
    for suffix in (".json", ".hb", ".wait"):
        try:
            os.remove(base + suffix)
        except OSError:
            pass


def bound_run(session_id):
    if not session_id:
        return None
    try:
        with open(os.path.join(sessions_dir(), _safe(session_id) + ".json")) as fh:
            return json.load(fh).get("run")
    except (OSError, ValueError):
        return None


def session_marker(session_id, name):
    return os.path.join(sessions_dir(), _safe(session_id) + "." + name)


def _safe(s):
    return re.sub(r"[^A-Za-z0-9._-]", "_", s)[:120]


def resolve_run(explicit=None):
    """--run, then EUREKA_RUN_ID, then the run bound to this Claude session."""
    return explicit or os.environ.get("EUREKA_RUN_ID") or bound_run(
        os.environ.get("CLAUDE_CODE_SESSION_ID"))


# ---------------------------------------------------------------- writing

def new_run_id(hint):
    slug = re.sub(r"[^A-Za-z0-9]+", "-", hint or "run").strip("-")[:40] or "run"
    return "%s-%s-%s" % (slug, time.strftime("%Y%m%d-%H%M%S"), os.urandom(2).hex())


def write_event(run_id, etype, task=None, data=None, by=None, session=None, pid=None):
    """Append one event line. Long strings in data move to blobs/. Returns the event."""
    d = run_dir(run_id)
    os.makedirs(d, exist_ok=True)
    data = dict(data or {})
    ev = {"v": PROTOCOL_VERSION, "ts": now_iso(), "run": run_id, "type": etype}
    if task:
        if not TASK_RE.match(task):
            raise ValueError("bad task id: %r" % task)
        ev["task"] = task
    if by:
        ev["by"] = by
    if session:
        ev["session"] = session
    if pid:
        ev["pid"] = pid
    ev["data"] = data
    line = json.dumps(ev, separators=(",", ":"), ensure_ascii=False)
    if len(line.encode()) > MAX_LINE:
        blobs = {}
        for k, val in list(data.items()):
            if isinstance(val, str) and len(val) > LONG_TEXT:
                blobs[k] = _write_blob(d, k, val)
                data[k] = val[:300] + "…"
        if blobs:
            data["blobs"] = blobs
        line = json.dumps(ev, separators=(",", ":"), ensure_ascii=False)
        if len(line.encode()) > MAX_LINE:
            ev["data"] = {"truncated": True, "blob": _write_blob(d, "event", json.dumps(data))}
            line = json.dumps(ev, separators=(",", ":"), ensure_ascii=False)
    fd = os.open(os.path.join(d, "events.jsonl"), os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o644)
    try:
        os.write(fd, (line + "\n").encode())
    finally:
        os.close(fd)
    return ev


def _write_blob(d, key, text):
    os.makedirs(os.path.join(d, "blobs"), exist_ok=True)
    name = "%s-%s-%s.txt" % (time.strftime("%Y%m%d-%H%M%S"), re.sub(r"\W", "", key)[:20], os.urandom(2).hex())
    with open(os.path.join(d, "blobs", name), "w") as fh:
        fh.write(text)
    return "blobs/" + name


# ---------------------------------------------------------------- reading

class RunState:
    """Folds a run's events into a state. Feed lines in file order; call view() to read it."""

    def __init__(self, run_id):
        self.id = run_id
        self.meta = {}
        self.started = None
        self.ended = None
        self.end = {}
        self.last_ts = None
        self.session_beats = {}     # session -> last heartbeat ts
        self.task_beats = {}        # task -> last heartbeat ts
        self.waiting = None
        self.tasks = {}
        self.order = []
        self.metrics = {}
        self.logs = []
        self.artifacts = []
        self.sessions = []
        self.count = 0

    def apply(self, ev):
        if not isinstance(ev, dict):
            return
        ts = parse_ts(ev.get("ts", ""))
        if ts is None:
            return
        self.count += 1
        t = ev.get("type")
        data = ev.get("data") if isinstance(ev.get("data"), dict) else {}
        task_id = ev.get("task")
        session = ev.get("session")
        if session and session not in self.sessions:
            self.sessions.append(session)
        if t == "heartbeat":
            if task_id:
                self.task_beats[task_id] = ts
            if session:
                self.session_beats[session] = ts
            if not task_id and not session:
                self.session_beats[""] = ts
            return
        self.last_ts = max(self.last_ts or ts, ts)
        task = self._task(task_id, ts, ev) if task_id else None
        if t == "run.start":
            self.meta = {k: data.get(k) for k in ("title", "skill", "key", "cwd", "repo", "branch", "tab")}
            self.started = ts
        elif t == "run.end":
            self.ended = ts
            self.end = {"status": data.get("status", "done"), "summary": data.get("summary")}
            self.waiting = None
        elif t == "task.start" and task is not None:
            # A second start of a running task (a retry on another account, or a caller that
            # started the row before claude-dispatch did) keeps the first start time, and keeps
            # a real title against the default one (the last part of the id).
            again = task.get("status") == "running" and task.get("started")
            task.update({"status": "running", "started": task["started"] if again else ts, "ended": None})
            for k in ("title", "kind", "expect_s", "model", "account"):
                if k in data:
                    if k == "title" and again and task.get("title") \
                            and data[k] == task_id.rsplit("/", 1)[-1]:
                        continue
                    task[k] = data[k]
            task["by"] = ev.get("by") or task.get("by")
            task["session"] = session or task.get("session")
        elif t == "task.progress" and task is not None:
            task["progress"] = {k: data.get(k) for k in ("done", "total", "unit", "note")}
        elif t == "task.end" and task is not None:
            task["status"] = data.get("status", "done")
            task["ended"] = ts
            task["summary"] = data.get("summary")
            task["outputs"] = data.get("outputs") or []
        elif t == "wait":
            self.waiting = {"on": data.get("on", "user"), "reason": data.get("reason"),
                            "since": ts, "task": task_id}
        elif t == "resume":
            self.waiting = None
        elif t == "metric":
            target = task["metrics"] if task is not None else self.metrics
            target[str(data.get("name"))] = data.get("value")
        elif t == "log":
            self.logs.append({"ts": ts, "level": data.get("level", "info"),
                              "msg": data.get("msg"), "task": task_id})
            self.logs = self.logs[-KEEP_LOGS:]
        elif t == "artifact":
            self.artifacts.append({"ts": ts, "path": data.get("path"),
                                   "label": data.get("label"), "task": task_id})

    def _task(self, task_id, ts, ev):
        if task_id not in self.tasks:
            parent = task_id.rsplit("/", 1)[0] if "/" in task_id else None
            if parent and parent not in self.tasks:
                self._task(parent, ts, ev)
            self.tasks[task_id] = {
                "id": task_id, "parent": parent, "title": task_id.rsplit("/", 1)[-1],
                "kind": None, "status": "running", "started": ts, "ended": None,
                "expect_s": None, "progress": None, "summary": None, "outputs": [],
                "metrics": {}, "last_ts": ts, "by": ev.get("by"), "session": ev.get("session"),
                "model": None, "account": None}
            self.order.append(task_id)
        self.tasks[task_id]["last_ts"] = ts
        return self.tasks[task_id]

    # ---- derived

    def _task_activity(self, task):
        best = task["last_ts"]
        for other in self.tasks.values():
            if other["id"].startswith(task["id"] + "/"):
                best = max(best, other["last_ts"])
                best = max(best, self.task_beats.get(other["id"], 0))
        best = max(best, self.task_beats.get(task["id"], 0))
        if task.get("session"):
            best = max(best, self.session_beats.get(task["session"], 0))
        return best

    def last_activity(self):
        beats = list(self.session_beats.values()) + list(self.task_beats.values())
        return max([self.last_ts or 0] + beats)

    def view(self, now=None, detail=True):
        now = now or time.time()
        act = self.last_activity()
        if self.ended:
            status = self.end.get("status", "done")
        elif self.waiting:
            status = "waiting"
        elif act and now - act > STALE_S:
            status = "stale"
        elif act and now - act > SILENT_S:
            status = "silent"
        else:
            status = "running"
        tasks = []
        for tid in self.order:
            task = dict(self.tasks[tid])
            task["activity"] = self._task_activity(self.tasks[tid])
            task["health"] = self._health(task, now)
            tasks.append(task)
        running = [t for t in tasks if t["status"] == "running"]
        current = running[-1] if running else None
        out = {
            "id": self.id, "status": status, "started": self.started, "ended": self.ended,
            "last_activity": act or None, "idle_s": round(now - act) if act else None,
            "waiting": self.waiting, "current": current["id"] if current else None,
            "current_title": current["title"] if current else None,
            "health": _worst([t["health"] for t in running]) if not self.ended else "ok",
            "summary": self.end.get("summary"), "metrics": self.metrics,
            "counts": {s: sum(1 for t in tasks if t["status"] == s)
                       for s in ("running", "done", "failed", "skipped", "stuck")},
            "sessions": self.sessions, "events": self.count,
            "stages": [{k: t[k] for k in ("id", "title", "status", "health", "progress",
                                          "started", "ended")}
                       for t in tasks if t["parent"] is None],
        }
        out.update(self.meta)
        if detail:
            out["tasks"] = tasks
            out["logs"] = self.logs
            out["artifacts"] = self.artifacts
        return out

    def _health(self, task, now):
        if task["status"] != "running" or self.ended:
            return "ok"
        if self.waiting:
            return "waiting"
        if now - task["activity"] > SILENT_S:
            return "silent"
        if task.get("expect_s") and task.get("started") and \
                now - task["started"] > OVERDUE_FACTOR * float(task["expect_s"]):
            return "overdue"
        return "ok"


def _worst(healths):
    for h in ("silent", "overdue", "waiting"):
        if h in healths:
            return h
    return "ok"


class RunReader:
    """Reads a run's events.jsonl incrementally. poll() returns True when new events arrived."""

    def __init__(self, run_id):
        self.id = run_id
        self.path = os.path.join(run_dir(run_id), "events.jsonl")
        self.offset = 0
        self.partial = b""
        self.state = RunState(run_id)

    def poll(self):
        try:
            size = os.path.getsize(self.path)
        except OSError:
            return False
        if size < self.offset:          # file replaced or truncated: start again
            self.offset, self.partial, self.state = 0, b"", RunState(self.id)
        if size == self.offset:
            return False
        with open(self.path, "rb") as fh:
            fh.seek(self.offset)
            chunk = fh.read(size - self.offset)
        self.offset = size
        lines = (self.partial + chunk).split(b"\n")
        self.partial = lines.pop()      # an unfinished last line waits for the next poll
        changed = False
        for raw in lines:
            if not raw.strip():
                continue
            try:
                self.state.apply(json.loads(raw))
                changed = True
            except ValueError:
                continue                # one bad line never stops the run's view
        return changed


def list_run_ids():
    try:
        names = os.listdir(runs_dir())
    except OSError:
        return []
    return sorted(n for n in names if ID_RE.match(n) and
                  os.path.isfile(os.path.join(runs_dir(), n, "events.jsonl")))


def load_run(run_id):
    r = RunReader(run_id)
    r.poll()
    return r.state
