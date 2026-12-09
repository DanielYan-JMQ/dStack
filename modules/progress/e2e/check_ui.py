#!/usr/bin/env python3
"""
check_ui — end-to-end checks of the dashboard page in headless Chrome, against a running server
that holds the scenarios from scenarios.py.

    python3 check_ui.py --url http://127.0.0.1:PORT --data <data-dir> [--shots <dir>]
                        [--restart-cmd "<shell command that starts the server again>"]

Prints one "ok:" or "FAIL:" line per check and exits 1 on any failure. With --shots it saves a
screenshot after each step, as evidence. With --restart-cmd it also checks the reconnecting
state: it is given the server's pid in $SERVER_PID, must stop it, start it again, and print
the new pid.
"""
import argparse
import json
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.realpath(__file__))
sys.path.insert(0, HERE)
from browser import Browser, BrowserError  # noqa: E402
import scenarios  # noqa: E402

ROWS_JS = """(() => {
  const out = []; let group = null;
  for (const el of document.querySelectorAll('#list .ghead .gt, #list button[data-act=run]')) {
    if (el.classList.contains('gt')) group = el.textContent.trim().toUpperCase();
    else out.push({group, id: el.dataset.id, text: el.innerText.replace(/\\s+/g, ' ')});
  }
  return out;
})()"""


class Checker:
    def __init__(self, shots):
        self.failed = 0
        self.shots = shots
        self.step = 0

    def check(self, cond, label, detail=""):
        if cond:
            print("  ok: " + label)
        else:
            self.failed += 1
            print("  FAIL: %s%s" % (label, (" — " + detail) if detail else ""))
        return cond

    def shot(self, browser, name):
        if self.shots:
            self.step += 1
            os.makedirs(self.shots, exist_ok=True)
            browser.screenshot(os.path.join(self.shots, "%02d-%s.png" % (self.step, name)))


def rows(b):
    return {r["id"]: r for r in b.eval(ROWS_JS) or []}


THEMES = (("civ", []), ("glass", ["th-glass"]), ("light", ["th-glass", "th-light"]))

BADGE_JS = """(() => { const o = {};
  for (const id of ['ui-waiting', 'ui-overdue', 'ui-failed']) {
    const el = document.querySelector('#list button[data-id="' + id + '"] .badge');
    o[id] = el ? getComputedStyle(el).color : null; }
  return o; })()"""


def themes(b, url, c):
    b.eval("localStorage.clear()")  # an earlier step acknowledged ui-failed
    for name, classes in THEMES:
        b.resize(1440, 900)
        b.goto(url + "/?theme=" + name)
        try:
            b.wait_for("document.querySelectorAll('#list button[data-act=run]').length >= 5", timeout=10)
        except BrowserError:
            pass
        got = b.eval("[...document.getElementById('app').classList].filter(x => x.startsWith('th-')).sort().join(' ')")
        c.check(got == " ".join(sorted(classes)), "[%s] ?theme= sets the theme" % name, "classes %r" % got)
        r = rows(b)
        c.check(r.get("ui-waiting", {}).get("group") == "NEEDS YOU" and r.get("ui-failed", {}).get("group") == "FAILED"
                and r.get("ui-overdue", {}).get("group") == "MAYBE STUCK",
                "[%s] the runs keep their groups" % name)
        hh = b.eval("Math.round(document.querySelector('header.top').getBoundingClientRect().height)")
        c.check(hh is not None and hh < 72, "[%s] the header sits on one row at 1440 px" % name, "height %spx" % hh)
        body = b.text("body")
        c.check(not re.search(r"\b(null|undefined|NaN)\b", body), "[%s] no null, undefined or NaN" % name)
        col = b.eval(BADGE_JS) or {}
        vals = [col.get(k) for k in ("ui-waiting", "ui-overdue", "ui-failed")]
        c.check(None not in vals and len(set(vals)) == 3,
                "[%s] needs you, maybe stuck and failed have 3 different colors" % name, str(col))
        b.click('#list button[data-id="ui-waiting"]')
        time.sleep(0.6)
        c.shot(b, "theme-%s" % name)
        b.key("Escape")
        b.resize(900, 900)
        b.click('#list button[data-id="ui-silent"]')
        time.sleep(0.6)
        alpha = b.eval(OPAQUE_JS)
        c.check(alpha is not None and alpha >= 0.95, "[%s] the narrow detail panel is opaque" % name,
                "background alpha %s" % alpha)
        c.shot(b, "theme-%s-narrow" % name)
        b.key("Escape")
    b.resize(1440, 900)
    # the switch: the t key moves to the next theme, and the choice survives a reload
    b.goto(url + "/?theme=civ")
    time.sleep(0.8)
    b.key("t")
    time.sleep(0.3)
    c.check(b.eval("document.getElementById('app').classList.contains('th-glass')"), "the t key switches to the next theme")
    b.click('[data-act="theme"][data-th="light"]')
    time.sleep(0.3)
    c.check(b.eval("localStorage.getItem('eureka-progress.theme')") == "light", "a theme button stores the choice")
    b.goto(url + "/")
    time.sleep(0.8)
    c.check(b.eval("document.getElementById('app').classList.contains('th-light')"),
            "the stored theme comes back after a reload")
    b.eval("localStorage.removeItem('eureka-progress.theme')")
    # each page load must close its live streams: an open EventSource holds one of the browser's
    # 6 connections per host, so without that a few reloads leave the next load hanging
    try:
        for _ in range(8):
            b.goto(url + "/")
        b.wait_for("document.querySelectorAll('#list button[data-act=run]').length >= 5", timeout=8)
        ok8 = True
    except BrowserError:
        ok8 = False
    c.check(ok8, "the page still loads after 8 reloads (streams are closed on pagehide)")


BOARD_JS = """(() => {
  const cols = [...document.querySelectorAll('#board .bcol')].map(c => {
    const r = c.getBoundingClientRect();
    return {key: [...c.classList].find(x => x.startsWith('col-')).slice(4),
            title: c.querySelector('.bt').textContent.trim(),
            n: c.querySelector('.bn').textContent.trim(),
            x: Math.round(r.left), y: Math.round(r.top), w: Math.round(r.width),
            ids: [...c.querySelectorAll('.bcard')].map(b => b.dataset.id),
            failed: [...c.querySelectorAll('.bcard.k-failed')].map(b => b.dataset.id)};
  });
  const t = document.querySelector('#board .bcard .bc-title');
  return {cols, board: !document.getElementById('board').hidden, list: !document.getElementById('list').hidden,
          title_px: t ? parseFloat(getComputedStyle(t).fontSize) : 0,
          grid_w: Math.round((document.querySelector('#board .bgrid') || document.body).getBoundingClientRect().width)};
})()"""

SHEET_JS = """(() => { const d = document.getElementById('detail').getBoundingClientRect();
  const m = document.getElementById('main').getBoundingClientRect();
  return {bottom: Math.round(d.bottom), h: Math.round(d.height), w: Math.round(d.width),
          main_bottom: Math.round(m.bottom), main_h: Math.round(m.height), main_w: Math.round(m.width)}; })()"""


def board(b, url, c):
    """The kanban layout: 4 state columns, landscape side by side, portrait with the Needs you band."""
    b.eval("localStorage.clear()")
    list_ids = None
    for name, _ in THEMES:
        # ---- landscape 1920x1080
        b.resize(1920, 1080)
        b.goto(url + "/?layout=board&theme=" + name)
        try:
            b.wait_for("document.querySelectorAll('#board .bcard').length >= 5", timeout=10)
        except BrowserError:
            pass
        d = b.eval(BOARD_JS) or {}
        cols = d.get("cols", [])
        of = {i: col["key"] for col in cols for i in col["ids"]}
        c.check(d.get("board") and not d.get("list"), "[%s] ?layout=board shows the board, not the list" % name)
        c.check([x["title"].lower() for x in cols] == ["needs you", "running", "stuck", "done"],
                "[%s] the board has 4 columns: Needs you, Running, Stuck, Done" % name, str([x["title"] for x in cols]))
        c.check(of.get("ui-waiting") == "needs" and of.get("ui-running") == "running"
                and of.get("ui-silent") == "stuck" and of.get("ui-overdue") == "stuck" and of.get("ui-failed") == "done",
                "[%s] each run is in the right column" % name, str(of))
        done = next((x for x in cols if x["key"] == "done"), {"ids": [], "failed": []})
        c.check(done["ids"][:1] == ["ui-failed"] and "ui-failed" in done["failed"],
                "[%s] the failed run is first in Done, marked failed" % name, str(done["ids"][:3]))
        c.check(all(x["n"] == str(len(x["ids"])) for x in cols), "[%s] each column header counts its cards" % name)
        c.check(len(set(x["y"] for x in cols)) == 1 and [x["x"] for x in cols] == sorted(x["x"] for x in cols),
                "[%s] landscape: the 4 columns sit side by side" % name)
        if list_ids is not None:
            c.check(set(of) == list_ids, "[%s] the board shows the same runs as the list" % name)
        body = b.text("body")
        c.check("Sign off the design" in b.text("#board"), "[%s] the Needs you card shows the wait reason" % name)
        c.check(not re.search(r"\b(null|undefined|NaN)\b", body), "[%s] board: no null, undefined or NaN" % name)
        b.click('#board button[data-id="ui-waiting"]')
        time.sleep(0.6)
        c.check("Engineering design" in b.text("#detail"), "[%s] a click on a card opens the detail" % name)
        c.shot(b, "board-%s" % name)
        b.key("Escape")
        if list_ids is None:
            b.key("b")
            time.sleep(0.4)
            c.check(b.eval("!document.getElementById('list').hidden"), "the b key switches back to the list")
            list_ids = set(rows(b))
            c.check(b.eval("localStorage.getItem('eureka-progress.layout')") == "list", "the layout choice is stored")
            b.eval("localStorage.removeItem('eureka-progress.layout')")

        # ---- portrait 1080x1920, no stored choice: the board comes up by itself, variant A
        b.resize(1080, 1920)
        b.goto(url + "/?theme=" + name)
        try:
            b.wait_for("document.querySelectorAll('#board .bcard').length >= 5", timeout=10)
        except BrowserError:
            pass
        d = b.eval(BOARD_JS) or {}
        cols = {x["key"]: x for x in d.get("cols", [])}
        c.check(d.get("board"), "[%s] portrait: the board is the default layout" % name)
        nd = cols.get("needs", {})
        rest = [cols.get(k, {}) for k in ("running", "stuck", "done")]
        c.check(nd.get("w", 0) >= d.get("grid_w", 1) - 4 and all(x.get("y", 0) > nd.get("y", 0) for x in rest)
                and len(set(x.get("y") for x in rest)) == 1,
                "[%s] portrait A: Needs you is a full-width band above 3 columns" % name,
                "needs w=%s grid=%s" % (nd.get("w"), d.get("grid_w")))
        c.check(d.get("title_px", 0) >= 18, "[%s] portrait: card titles are at least 18 px" % name,
                "%s px" % d.get("title_px"))
        b.click('#board button[data-id="ui-running"]')
        time.sleep(0.6)
        sh = b.eval(SHEET_JS) or {}
        c.check(abs(sh.get("bottom", 0) - sh.get("main_bottom", -9)) <= 2 and sh.get("w", 0) >= sh.get("main_w", 1) - 2
                and 0.45 <= sh.get("h", 0) / max(sh.get("main_h", 1), 1) <= 0.65,
                "[%s] portrait: the detail opens as a bottom sheet" % name, str(sh))
        c.shot(b, "board-%s-portrait" % name)
        b.key("Escape")
        time.sleep(0.3)
        c.check(b.eval("document.getElementById('detail').hidden"), "[%s] portrait: Escape closes the sheet" % name)

    # ---- portrait variant B: 4 narrow columns in one row
    b.click('[data-act="pvar"][data-v="b"]')
    time.sleep(0.4)
    cols = (b.eval(BOARD_JS) or {}).get("cols", [])
    c.check(len(cols) == 4 and len(set(x["y"] for x in cols)) == 1, "portrait B: 4 columns in one row")
    c.shot(b, "board-portrait-b")
    b.eval("localStorage.clear()")
    b.resize(1440, 900)


OPAQUE_JS = """(() => {
  for (let el = document.getElementById('detail'); el; el = el.parentElement) {
    const m = getComputedStyle(el).backgroundColor.match(/[\\d.]+/g);
    if (!m) continue;
    const a = m.length > 3 ? parseFloat(m[3]) : 1;
    if (a > 0) return a;
  }
  return 0; })()"""


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--url", required=True)
    ap.add_argument("--data", required=True)
    ap.add_argument("--shots")
    ap.add_argument("--restart-cmd")
    ap.add_argument("--server-pid")
    a = ap.parse_args()
    c = Checker(a.shots)
    url = a.url.rstrip("/")

    try:
        with Browser(1440, 900) as b:
            # ---- overview
            b.goto(url + "/")
            try:
                b.wait_for("document.querySelectorAll('#list button[data-act=run]').length >= 5", timeout=15)
            except BrowserError:
                pass
            r = rows(b)
            c.shot(b, "overview")
            c.check("ui-waiting" in r, "the page loads runs from the live stream", b.text("#list")[:200])
            expect = {"ui-waiting": "NEEDS YOU", "ui-silent": "MAYBE STUCK", "ui-overdue": "MAYBE STUCK",
                      "ui-failed": "FAILED", "ui-running": "RUNNING"}
            for rid, grp in expect.items():
                got = r.get(rid, {}).get("group")
                c.check(got == grp, "%s is under %s" % (rid, grp), "got %r" % got)
            text = lambda rid: r.get(rid, {}).get("text", "")
            c.check("Sign off the design" in text("ui-waiting"), "the wait reason is shown on the row")
            c.check("overdue" in text("ui-overdue").lower(), "the overdue run carries the Overdue label")
            c.check(re.search(r"stage 2\b", text("ui-waiting"), re.I) is not None, "the row shows the current stage",
                    text("ui-waiting"))
            c.check(not any(re.search(r"stage \d+/\d+", x["text"], re.I) for x in r.values()),
                    "stage labels have no total (future stages are unknown)")
            c.check("Silent run" in text("ui-silent"), "a run with no key, repo or branch still renders")
            body = b.text("body")
            c.check(not re.search(r"\b(null|undefined|NaN)\b", body), "no null, undefined or NaN in the page",
                    ", ".join(sorted(set(re.findall(r"\b(?:null|undefined|NaN)\b", body)))))
            c.check(b.eval("document.querySelectorAll('#list img').length") == 0,
                    "run titles are escaped (no injected <img>)")
            c.check("<img src=x onerror" in text("ui-xss"), "the escaped title is shown as text")
            c.check(b.eval("document.title").startswith("(1)"), "the tab title counts runs that need you",
                    b.eval("document.title"))
            hh = b.eval("Math.round(document.querySelector('header.top').getBoundingClientRect().height)")
            c.check(hh is not None and hh < 72, "the header sits on one row at 1440 px", "height %spx" % hh)

            # ---- detail, opened by a click
            b.click('#list button[data-id="ui-waiting"]')
            b.wait_for("!document.getElementById('detail').hidden", timeout=5)
            b.wait_for("document.getElementById('detail').innerText.includes('Engineering design')", timeout=5)
            d = b.text("#detail")
            c.shot(b, "detail-waiting")
            c.check("tab 7" in d, "detail shows the tab label")
            c.check("Requirements" in d and "Engineering design" in d, "detail shows the stage timeline")
            c.check("waiting on you" in d.lower(), "detail shows the waiting banner")
            c.check("Approved after 1 round" in d, "detail shows a task summary")
            b.key("Escape")
            time.sleep(0.4)
            c.check(b.eval("document.getElementById('detail').hidden"), "Escape closes the detail")

            # ---- keyboard: n opens the next run that needs you
            b.key("n")
            time.sleep(0.5)
            c.check("Waiting run" in b.text("#detail"), "the n key opens the run that needs you")
            b.key("Escape")

            # ---- escaping in the detail
            b.click('#list button[data-id="ui-xss"]')
            time.sleep(0.6)
            c.check(b.eval("document.querySelectorAll('#detail b').length") == 0 and "<b>bold</b>" in b.text("#detail"),
                    "task titles are escaped in the detail")
            b.key("Escape")

            # ---- acknowledge a failed run (kept in the browser)
            b.click('#list button[data-id="ui-failed"]')
            time.sleep(0.5)
            has_ack = b.eval("!!document.querySelector('#detail [data-act=ack]')")
            if c.check(has_ack, "a failed run offers Acknowledge"):
                b.click("#detail [data-act=ack]")
                time.sleep(0.5)
                c.shot(b, "acknowledged")
                c.check("acknowledged" in rows(b).get("ui-failed", {}).get("text", "").lower()
                        or rows(b).get("ui-failed", {}).get("group") != "FAILED",
                        "acknowledging marks the run or moves it out of FAILED")
                saved = b.eval("Object.keys(localStorage).filter(k => k.startsWith('eureka-progress.')).join(',')")
                c.check(bool(saved), "the acknowledgement is stored in localStorage", saved or "nothing stored")
            b.key("Escape")

            # ---- search
            b.key("/")
            b.eval("(() => { const q = document.getElementById('q'); q.value = 'Silent';"
                   " q.dispatchEvent(new Event('input', {bubbles: true})); })()")
            time.sleep(0.5)
            ids = list(rows(b))
            c.check(ids == ["ui-silent"], "search filters the list", "rows: %s" % ids)
            b.eval("(() => { const q = document.getElementById('q'); q.value = '';"
                   " q.dispatchEvent(new Event('input', {bubbles: true})); })()")
            time.sleep(0.4)

            # ---- live update
            scenarios.write_run(a.data, scenarios.LATE[0], scenarios.LATE[1])
            try:
                b.wait_for("!!document.querySelector('#list button[data-id=\"ui-late\"]')", timeout=8)
                live = True
            except BrowserError:
                live = False
            c.check(live, "a new run appears live, without a reload")
            c.shot(b, "live-update")

            # ---- reconnecting
            if a.restart_cmd:
                env = dict(os.environ, SERVER_PID=a.server_pid or "")
                proc = subprocess.Popen(["/bin/sh", "-c", a.restart_cmd], env=env,
                                        stdout=subprocess.PIPE, text=True)
                try:
                    b.wait_for("document.getElementById('liveLabel').textContent.toUpperCase().includes('RECONNECT')",
                               timeout=10)
                    lost = True
                except BrowserError:
                    lost = False
                c.shot(b, "reconnecting")
                c.check(lost, "a stopped server shows the reconnecting state",
                        b.eval("document.getElementById('liveLabel').textContent"))
                hh = b.eval("Math.round(document.querySelector('header.top').getBoundingClientRect().height)")
                c.check(hh is not None and hh < 72, "the header stays on one row while reconnecting",
                        "height %spx" % hh)
                new_pid = (proc.communicate(timeout=30)[0] or "").strip().splitlines()[-1:] or [""]
                try:
                    b.wait_for("document.getElementById('liveLabel').textContent.toUpperCase() === 'LIVE'",
                               timeout=20)
                    back = True
                except BrowserError:
                    back = False
                c.check(back, "the page goes live again when the server returns")
                print("SERVER_PID=" + new_pid[0])

            # ---- narrow width: the detail covers the list fully
            b.resize(900, 900)
            b.click('#list button[data-id="ui-silent"]')
            time.sleep(0.6)
            c.shot(b, "narrow-detail")
            alpha = b.eval("""(() => {
              for (let el = document.getElementById('detail'); el; el = el.parentElement) {
                const m = getComputedStyle(el).backgroundColor.match(/[\\d.]+/g);
                if (!m) continue;
                const a = m.length > 3 ? parseFloat(m[3]) : 1;
                if (a > 0) return a;
              }
              return 0; })()""")
            c.check(alpha is not None and alpha >= 0.95, "the narrow detail panel is opaque",
                    "background alpha %s" % alpha)
            b.resize(1440, 900)

            # ---- mock mode
            b.goto(url + "/?mock=1")
            b.wait_for("document.querySelectorAll('#list button[data-act=run]').length >= 5", timeout=8)
            c.check(True, "mock mode renders fake runs")
            c.shot(b, "mock")

            # ---- themes: every theme shows the same data and keeps the rules above
            themes(b, url, c)

            # ---- board layout: landscape and portrait, in every theme
            board(b, url, c)
    except BrowserError as e:
        c.check(False, "browser session", str(e))

    print("RESULT: %s" % ("PASS" if not c.failed else "%d FAILED" % c.failed))
    return 1 if c.failed else 0


if __name__ == "__main__":
    sys.exit(main())
