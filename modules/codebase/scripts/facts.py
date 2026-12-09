"""
facts.py — the one parser for typed CF-N fact lines in a feature's outputs/code_facts.md.

Used by bin/code-facts (number and check the lines) and bin/route-signals (count repos and
contracts). Both read the same rule here, so they never disagree about a line.

A typed fact line (docs/requirement-module-design.md section 7.1), fields in this order:

  - CF-N · <level> · repo: <label> · path: <file>:<line or a-b> · surface: <surface> · <fact text> [· consumers: <label>, …]

- level: L2 (one real file:line), L3 (the whole path read through; the fact text holds the chain
  with `→`), L4 (a run; written only by prove-probe; path is outputs/probes/Q-N.txt:1, or
  Q-N-<suffix>.txt:1, and the text names that Q-N).
- consumers: only as the last field. `none`, `-`, `n/a`, `unknown` mean no consumers. A fact with
  consumers names the fact that shows the call in the consumer repo: `(caller: CF-M)`.
- A fact text may say `replaces CF-M`: CF-M was wrong (or badly written), and this fact takes its
  place. CF-M may be any earlier fact line, typed or not. check no longer reports the problems of a
  replaced fact, and route-signals does not count it. So a bad line is fixed by a new line, never by
  an edit.

Every list item that starts with a fact id is a fact: `- CF-5 …`, `* CF-5: …`, `- **CF-5** …`. One
that does not have the typed shape is "untyped".
"""
import re

ITEM = re.compile(r"^\s*[-*]\s+\**\s*CF-(\d+)\b\**\s*(.*)$")
SURFACES = ("screen", "endpoint", "command", "table", "event", "config", "job", "none")
LEVELS = ("L2", "L3", "L4")
PATH = re.compile(r"^\S.*:\d+(-\d+)?$")
PROBE_PATH = re.compile(r"^outputs/probes/(Q-\d+)(-[a-z0-9]+)?\.txt:1$")
NO_CONSUMER = {"", "none", "-", "n/a", "na", "unknown"}
REPLACES = re.compile(r"\breplaces\s+CF-(\d+)\b", re.I)
CALLER = re.compile(r"\bcaller:\s*CF-(\d+)\b", re.I)
REPO_LABEL = re.compile(r"([A-Za-z0-9][\w.-]*)\s*(?:=|@)")


def label(v):
    return v.strip().strip("`").strip().lower()


def parse(line):
    """None when the line is not a fact. Otherwise a dict with num, line, ok, problems and, when
    ok, level, repo, path, surface, text, consumers, replaces, caller."""
    m = ITEM.match(line)
    if not m:
        return None
    f = {"num": int(m.group(1)), "line": line, "ok": False, "problems": []}
    rest = m.group(2).strip()
    if not rest.startswith("·"):
        f["problems"].append("the id must be followed by ' · ' and the typed fields")
        return f
    parts = [x.strip() for x in rest[1:].split("·")]
    if len(parts) < 5:
        f["problems"].append("needs: CF-N · level · repo: · path: · surface: · fact text")
        return f
    level = parts[0]
    if level not in LEVELS:
        f["problems"].append("proof level %r; use L2, L3 or L4" % level)
    vals = {}
    for key, part in zip(("repo", "path", "surface"), parts[1:4]):
        k, sep, v = part.partition(":")
        if not sep or k.strip().lower() != key or not v.strip():
            f["problems"].append("field %s must be '%s: <value>'" % (key, key))
        else:
            vals[key] = v.strip()
    if "path" in vals and not PATH.match(vals["path"]):
        f["problems"].append("path must be '<file>:<line>' or '<file>:<a>-<b>'")
    if "surface" in vals and label(vals["surface"]) not in SURFACES:
        f["problems"].append("surface must be one of %s" % "|".join(SURFACES))
    tail = parts[4:]
    consumers = []
    if tail and tail[-1].lower().startswith("consumers:"):
        raw = tail[-1].split(":", 1)[1]
        if not raw.strip():
            f["problems"].append("'consumers:' with no repo")
        consumers = [label(c) for c in raw.split(",")]
        consumers = [c for c in consumers if c not in NO_CONSUMER]
        tail = tail[:-1]
    text = " · ".join(tail).strip()
    if not text:
        f["problems"].append("the fact text is empty")
    if level == "L4":
        pm = PROBE_PATH.match(vals.get("path", ""))
        if not pm:
            f["problems"].append("an L4 fact needs 'path: outputs/probes/Q-N.txt:1'")
        elif not re.search(r"\b%s\b" % re.escape(pm.group(1)), text):
            f["problems"].append("an L4 fact must name %s in its text" % pm.group(1))
    if level == "L3" and "→" not in text:
        f["problems"].append("an L3 fact must show the path it read, as 'a.php:1 → b.php:2' in its text")
    if f["problems"]:
        return f
    rp = REPLACES.search(text)
    cl = CALLER.search(text)
    f.update(ok=True, level=level, repo=label(vals["repo"]), path=vals["path"],
             surface=label(vals["surface"]), text=text, consumers=consumers,
             replaces=int(rp.group(1)) if rp else None, caller=int(cl.group(1)) if cl else None)
    return f


def read(path):
    """(header_labels, facts) for a code_facts.md file. header_labels is None when the file has
    no line that starts with 'Repos'."""
    labels, facts = None, []
    with open(path, encoding="utf-8") as fh:
        for n, line in enumerate(fh.read().splitlines(), 1):
            if line.startswith("Repos"):
                labels = labels or set()
                body = line.split(":", 1)[1] if ":" in line else ""
                labels.update(label(x) for x in REPO_LABEL.findall(body))
                continue
            f = parse(line)
            if f:
                f["n"] = n
                facts.append(f)
    return labels, facts


def replaced(facts):
    """The numbers of facts that a later valid fact replaces."""
    return {f["replaces"] for f in facts if f["ok"] and f["replaces"] and f["replaces"] < f["num"]}


def check(labels, facts):
    """Problems across the whole file, as 'line N: text' strings."""
    out, seen = [], {}
    by_num = {f["num"]: f for f in facts if f["ok"]}
    nums = [f["num"] for f in facts]
    gone = replaced(facts)
    if labels is None and facts:
        out.append("line 1: the file needs a 'Repos: <label>=<path> @ <sha>' header line before the facts")
    for f in facts:
        n = f["n"]
        dup = f["num"] in seen
        seen.setdefault(f["num"], n)
        if f["num"] in gone:
            continue                       # replaced by a later fact: its problems no longer count
        if dup:
            out.append("line %d: CF-%d is used twice (first on line %d)" % (n, f["num"], seen[f["num"]]))
        out += ["line %d: %s" % (n, p) for p in f["problems"]]
        if not f["ok"]:
            continue
        if labels is not None:
            for r in [f["repo"]] + f["consumers"]:
                if r not in labels:
                    out.append("line %d: repo %r is not in a 'Repos' header line" % (n, r))
        if f["replaces"] is not None and (f["replaces"] >= f["num"] or f["replaces"] not in nums):
            out.append("line %d: 'replaces CF-%d' must name an earlier fact" % (n, f["replaces"]))
        other = [c for c in f["consumers"] if c != f["repo"]]
        if other:
            c = by_num.get(f["caller"]) if f["caller"] else None
            if not c or c["repo"] not in other:
                out.append("line %d: a fact with consumers needs '(caller: CF-M)', a fact in %s that shows the call"
                           % (n, " or ".join(other)))
    return out
