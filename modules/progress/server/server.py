#!/usr/bin/env python3
"""
eureka progress server — reads ~/.claude/eureka-progress (mounted read-only at /data in Docker)
and serves every run live to a browser. Standard library only.

API (all JSON unless noted):
  GET /api/health                       {ok, protocol}
  GET /api/runs[?all=1]                 run summaries, newest activity first. Default: active runs
                                        plus runs that ended in the last 24 h
  GET /api/runs/<id>                    one run in full: tasks tree, logs, artifacts, metrics
  GET /api/runs/<id>/events?after=N     raw event lines N.. (at most 500), for a timeline
  GET /api/runs/<id>/blobs/<name>       a long text an event moved to a blob (text/plain)
  GET /api/stream                       SSE. `runs` (all summaries) on connect, then `run`
                                        (one summary) whenever a run changes
  GET /api/stream?run=<id>              SSE. `detail` (the full run) on connect and on change
  GET /                                 the page in static/

The server polls the files every second: Docker bind mounts on macOS miss file events.
"""
import json
import os
import re
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

HERE = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, os.path.dirname(HERE))      # modules/progress (host) or /app (image)
import progress_core as pc  # noqa: E402

STATIC = os.path.join(HERE, "static")
POLL_S = float(os.environ.get("EUREKA_PROGRESS_POLL_S", "1"))
RECENT_S = 24 * 3600
BLOB_RE = re.compile(r"^[A-Za-z0-9._-]+\.txt$")
VOLATILE = ("idle_s",)          # changes every second; the page computes it from last_activity


class Hub:
    def __init__(self):
        self.readers = {}
        self.summaries = {}
        self.details = {}
        self.version = 0
        self.cond = threading.Condition()
        self.lock = threading.RLock()       # the tick thread folds events while handlers read views

    def tick(self):
        with self.lock:
            self._tick()

    def _tick(self):
        now = time.time()
        changed = []
        for rid in pc.list_run_ids():
            reader = self.readers.get(rid)
            if reader is None:
                reader = self.readers[rid] = pc.RunReader(rid)
            reader.poll()
            summary = reader.state.view(now, detail=False)
            key = {k: v for k, v in summary.items() if k not in VOLATILE}
            old = self.summaries.get(rid)
            if old is None or old[0] != key:
                self.summaries[rid] = (key, summary)
                self.details.pop(rid, None)
                changed.append(rid)
            else:
                self.summaries[rid] = (key, summary)
        for rid in list(self.readers):
            if not os.path.isdir(pc.run_dir(rid)):   # pruned
                self.readers.pop(rid)
                self.summaries.pop(rid, None)
                changed.append(rid)
        if changed:
            with self.cond:
                self.version += 1
                self.last_changed = changed
                self.cond.notify_all()

    def loop(self):
        while True:
            try:
                self.tick()
            except Exception as e:  # keep serving; one bad tick must not stop the server
                print("tick error: %s" % e, file=sys.stderr)
            time.sleep(POLL_S)

    def runs(self, include_all=False):
        now = time.time()
        out = []
        for rid, (_, s) in list(self.summaries.items()):
            s = dict(s)
            if s.get("last_activity"):
                s["idle_s"] = round(now - s["last_activity"])
            if include_all or not s.get("ended") or now - s["ended"] < RECENT_S:
                out.append(s)
        out.sort(key=lambda s: s.get("last_activity") or 0, reverse=True)
        return out

    def detail(self, rid):
        with self.lock:
            reader = self.readers.get(rid)
            return reader.state.view(time.time()) if reader else None

    def wait(self, version, timeout):
        with self.cond:
            self.cond.wait_for(lambda: self.version != version, timeout=timeout)
            return self.version, getattr(self, "last_changed", [])


HUB = Hub()


class Handler(BaseHTTPRequestHandler):
    server_version = "eureka-progress/1"

    def log_message(self, fmt, *args):
        if os.environ.get("EUREKA_PROGRESS_ACCESS_LOG"):
            super().log_message(fmt, *args)

    def send_json(self, obj, code=200):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def send_text(self, text, ctype="text/plain; charset=utf-8", code=200):
        body = text.encode() if isinstance(text, str) else text
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        url = urlparse(self.path)
        q = parse_qs(url.query)
        parts = [p for p in url.path.split("/") if p]
        try:
            if parts == ["api", "health"]:
                return self.send_json({"ok": True, "protocol": pc.PROTOCOL_VERSION})
            if parts == ["api", "runs"]:
                return self.send_json(HUB.runs(include_all="all" in q))
            if len(parts) >= 3 and parts[:2] == ["api", "runs"]:
                rid = parts[2]
                if not pc.ID_RE.match(rid) or rid not in HUB.readers:
                    return self.send_json({"error": "no such run"}, 404)
                if len(parts) == 3:
                    return self.send_json(HUB.detail(rid))
                if parts[3:] == ["events"]:
                    return self.send_json(self.events(rid, int(q.get("after", ["0"])[0])))
                if len(parts) == 5 and parts[3] == "blobs" and BLOB_RE.match(parts[4]):
                    path = os.path.join(pc.run_dir(rid), "blobs", parts[4])
                    if os.path.isfile(path):
                        with open(path, "rb") as fh:
                            return self.send_text(fh.read())
                return self.send_json({"error": "not found"}, 404)
            if parts == ["api", "stream"]:
                return self.stream(q.get("run", [None])[0])
            return self.static(url.path)
        except (BrokenPipeError, ConnectionResetError):
            return None
        except ValueError as e:
            return self.send_json({"error": str(e)}, 400)

    def events(self, rid, after):
        out = []
        with open(os.path.join(pc.run_dir(rid), "events.jsonl"), "rb") as fh:
            for i, raw in enumerate(fh):
                if i < after:
                    continue
                if len(out) >= 500 or not raw.endswith(b"\n"):
                    break
                try:
                    out.append(json.loads(raw))
                except ValueError:
                    out.append({"invalid": True})
        return {"after": after, "next": after + len(out), "events": out}

    def stream(self, rid):
        if rid is not None and (not pc.ID_RE.match(rid) or rid not in HUB.readers):
            return self.send_json({"error": "no such run"}, 404)
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "keep-alive")
        self.end_headers()

        def send(event, data):
            self.wfile.write(("event: %s\ndata: %s\n\n" % (event, json.dumps(data))).encode())
            self.wfile.flush()

        version = HUB.version
        if rid:
            send("detail", HUB.detail(rid))
        else:
            send("runs", HUB.runs())
        while True:
            new, changed = HUB.wait(version, timeout=15)
            if new == version:
                self.wfile.write(b": ping\n\n")      # keeps proxies and the browser connection open
                self.wfile.flush()
                continue
            version = new
            if rid:
                if rid in changed:
                    send("detail", HUB.detail(rid))
            else:
                for c in changed:
                    summary = HUB.summaries.get(c)
                    send("run", summary[1] if summary else {"id": c, "removed": True})

    def static(self, path):
        name = "index.html" if path in ("", "/") else path.lstrip("/")
        full = os.path.realpath(os.path.join(STATIC, name))
        if not full.startswith(os.path.realpath(STATIC) + os.sep) or not os.path.isfile(full):
            return self.send_json({"error": "not found"}, 404)
        ctype = {".html": "text/html; charset=utf-8", ".js": "text/javascript",
                 ".css": "text/css", ".svg": "image/svg+xml",
                 ".woff2": "font/woff2", ".txt": "text/plain; charset=utf-8"}.get(os.path.splitext(full)[1],
                                                                  "application/octet-stream")
        with open(full, "rb") as fh:
            return self.send_text(fh.read(), ctype)


class Server(ThreadingHTTPServer):
    daemon_threads = True

    def handle_error(self, request, client_address):
        # A browser closing a live stream is normal. Log only real errors.
        if not isinstance(sys.exc_info()[1], (ConnectionError, BrokenPipeError)):
            super().handle_error(request, client_address)


def main():
    host = os.environ.get("EUREKA_PROGRESS_HOST", "127.0.0.1")
    port = int(os.environ.get("EUREKA_PROGRESS_PORT", "47821"))
    HUB.tick()
    threading.Thread(target=HUB.loop, daemon=True).start()
    srv = Server((host, port), Handler)
    print("eureka progress on http://%s:%d (data %s)" % (host, port, pc.root()), flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
