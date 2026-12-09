"""
browser — a minimal headless Chrome driver over the DevTools protocol, standard library only.

Chrome runs with --remote-debugging-pipe: it reads commands on fd 3 and writes replies on fd 4,
one JSON message per NUL byte. No websocket, no Playwright, no npm. Used by
tests/test-progress-ui.sh and the /eureka:progress-verify skill.

    from browser import Browser
    with Browser(width=1440, height=900) as b:
        b.goto("http://127.0.0.1:47821/")
        b.wait_for("document.querySelectorAll('[data-act=run]').length > 0", timeout=10)
        print(b.eval("document.title"))
        b.key("n")                       # a keyboard shortcut
        b.screenshot("/tmp/list.png")
"""
import base64
import glob
import json
import os
import shutil
import subprocess
import tempfile
import time


def find_chrome():
    cands = [os.environ.get("CHROME"),
             "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"]
    cands += sorted(glob.glob(os.path.expanduser(
        "~/Library/Caches/ms-playwright/chromium-*/chrome-mac*/Chromium.app/Contents/MacOS/Chromium")))
    cands += [shutil.which("google-chrome"), shutil.which("chromium"), shutil.which("chromium-browser")]
    for c in cands:
        if c and os.path.isfile(c) and os.access(c, os.X_OK):
            return c
    return None


class BrowserError(RuntimeError):
    pass


class Browser:
    def __init__(self, width=1440, height=900, chrome=None):
        self.chrome = chrome or find_chrome()
        if not self.chrome:
            raise BrowserError("no Chrome found (set CHROME=/path/to/chrome)")
        self.width, self.height = width, height
        self.next_id = 0
        self.buf = b""
        self.session = None
        self.console = []

    # ---- process and pipe

    def __enter__(self):
        self.profile = tempfile.mkdtemp(prefix="eureka-browser-")
        to_chrome_r, self.to_chrome = os.pipe()
        self.from_chrome, from_chrome_w = os.pipe()

        args = [self.chrome, "--headless=new", "--remote-debugging-pipe", "--disable-gpu",
                "--no-first-run", "--no-default-browser-check", "--hide-scrollbars",
                "--user-data-dir=" + self.profile,
                "--window-size=%d,%d" % (self.width, self.height), "about:blank"]
        # Chrome reads fd 3 and writes fd 4. A shell redirection puts the pipe ends there.
        self.proc = subprocess.Popen(
            ["/bin/sh", "-c", 'exec "$@" 3<&%d 4>&%d'
             % (to_chrome_r, from_chrome_w), "sh"] + args,
            pass_fds=(to_chrome_r, from_chrome_w),
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        os.close(to_chrome_r)
        os.close(from_chrome_w)
        target = self.send("Target.createTarget", {"url": "about:blank"})["targetId"]
        self.session = self.send("Target.attachToTarget",
                                 {"targetId": target, "flatten": True})["sessionId"]
        for domain in ("Page", "Runtime"):
            self.call(domain + ".enable")
        self.call("Emulation.setDeviceMetricsOverride",
                  {"width": self.width, "height": self.height, "deviceScaleFactor": 1, "mobile": False})
        return self

    def __exit__(self, *exc):
        try:
            self.send("Browser.close", timeout=3)
        except Exception:
            pass
        try:
            self.proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            self.proc.kill()
        for fd in (self.to_chrome, self.from_chrome):
            try:
                os.close(fd)
            except OSError:
                pass
        shutil.rmtree(self.profile, ignore_errors=True)

    def _read_message(self, deadline):
        import select
        while b"\0" not in self.buf:
            left = deadline - time.time()
            if left <= 0:
                raise BrowserError("timeout waiting for Chrome")
            ready, _, _ = select.select([self.from_chrome], [], [], left)
            if ready:
                chunk = os.read(self.from_chrome, 1 << 20)
                if not chunk:
                    raise BrowserError("Chrome closed the pipe")
                self.buf += chunk
        raw, self.buf = self.buf.split(b"\0", 1)
        return json.loads(raw)

    def send(self, method, params=None, session=None, timeout=15):
        self.next_id += 1
        msg = {"id": self.next_id, "method": method, "params": params or {}}
        if session:
            msg["sessionId"] = session
        os.write(self.to_chrome, json.dumps(msg).encode() + b"\0")
        deadline = time.time() + timeout
        while True:
            try:
                reply = self._read_message(deadline)
            except BrowserError as e:
                raise BrowserError("%s (%s)" % (e, method))
            if reply.get("method") == "Runtime.consoleAPICalled":
                args = reply["params"].get("args", [])
                self.console.append(" ".join(str(a.get("value", a.get("description", ""))) for a in args))
            if reply.get("id") == self.next_id:
                if "error" in reply:
                    raise BrowserError("%s: %s" % (method, reply["error"].get("message")))
                return reply.get("result", {})

    def call(self, method, params=None, timeout=15):
        return self.send(method, params, session=self.session, timeout=timeout)

    # ---- page actions

    def goto(self, url, settle=0.3):
        self.call("Page.navigate", {"url": url})
        self.wait_for("document.readyState === 'complete'", timeout=15)
        time.sleep(settle)

    def eval(self, expression):
        r = self.call("Runtime.evaluate", {"expression": expression, "returnByValue": True,
                                           "awaitPromise": True})
        if "exceptionDetails" in r:
            raise BrowserError("JS error: %s" % r["exceptionDetails"].get("text"))
        return r.get("result", {}).get("value")

    def wait_for(self, expression, timeout=10, interval=0.2):
        deadline = time.time() + timeout
        last = None
        while time.time() < deadline:
            try:
                last = self.eval(expression)
                if last:
                    return last
            except BrowserError:
                pass
            time.sleep(interval)
        raise BrowserError("timed out after %ss waiting for: %s" % (timeout, expression))

    def click(self, selector):
        ok = self.eval("(() => { const e = document.querySelector(%s); if (!e) return false;"
                       " e.click(); return true; })()" % json.dumps(selector))
        if not ok:
            raise BrowserError("no element matches %s" % selector)

    def key(self, key):
        """Press one key: a character, or Escape / Enter / Tab / ArrowDown / ArrowUp."""
        codes = {"Escape": 27, "Enter": 13, "Tab": 9, "ArrowDown": 40, "ArrowUp": 38}
        base = {"key": key, "windowsVirtualKeyCode": codes.get(key, ord(key.upper()[0]))}
        if key not in codes:
            base["text"] = key
        self.call("Input.dispatchKeyEvent", dict(base, type="keyDown"))
        self.call("Input.dispatchKeyEvent", dict(base, type="keyUp"))

    def text(self, selector="body"):
        return self.eval("(document.querySelector(%s) || {}).innerText || ''" % json.dumps(selector))

    def screenshot(self, path, full_page=False):
        params = {"format": "png"}
        if full_page:
            params["captureBeyondViewport"] = True
        data = self.call("Page.captureScreenshot", params, timeout=30)["data"]
        with open(path, "wb") as fh:
            fh.write(base64.b64decode(data))
        return path

    def resize(self, width, height):
        self.width, self.height = width, height
        self.call("Emulation.setDeviceMetricsOverride",
                  {"width": width, "height": height, "deviceScaleFactor": 1, "mobile": False})
