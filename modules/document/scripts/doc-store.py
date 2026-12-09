#!/usr/bin/env python3
"""doc-store — the file side of /eureka:doc-compose.

Subcommands (all print JSON to stdout):
  config                              vault path, standards folder, types, reviewers, last-used choices
  remember [--type T] [--destination D]
                                      store the last-used choices (the dialog lists them first)
  workdir --title TITLE [--prune-days N]
                                      make a work folder for one run (brief, drafts, review files);
                                      removes work folders older than N days (default 14; 0 = keep)
  similar --dest DIR --title TITLE [--type T]
                                      docs under DIR whose names share words with TITLE; each hit
                                      gives the "existing" path to pass to prepare
  prepare (--dest DIR --title TITLE [--type T] [--new] | --existing PATH) [--dry-run]
                                      make or reuse the doc folder; archive the old text first;
                                      --new fails when the doc already exists
  write --doc-file F --input DRAFT [--accept-hits]
                                      replace the doc with DRAFT: check the draft for secrets and
                                      AI attribution (refuse on a hit), copy the current text to
                                      _versions/, then replace atomically
  write --file F --input DRAFT [--accept-hits]
                                      write DRAFT to a file the calling skill owns (for example a
                                      session digest in the record folder): the same checks, no doc
                                      folder; F's folder must exist; never replaces a file that holds
                                      other text (give a new path); the new file is mode 600
  check --file F                      look for secrets and AI attribution; exit 1 on a hit
                                      (a .json file is checked value by value)
  redact --input F --output G         copy F to G with secret values replaced by [redacted: <what>]
  wait --file F [--max S]             wait until F exists (a background review's exit-code file);
                                      exit 1 after S seconds (default 540)
  meta --doc-dir DIR --type T [--source JSON]... | [--source-file F] [--set KEY=JSON]... [--add KEY=JSON]...
                                      write meta.json; keep fields it is not given (published, …);
                                      --add appends to a list field (reviews)
  chat locate [--session ID] [--cwd DIR]
                                      this session's transcript (from --session or
                                      CLAUDE_CODE_SESSION_ID); else candidates, marked "guessed"
  chat turns --transcript F [--role user|all] [--grep TEXT] [--since T] [--until T] [--max-chars N] [--redact] [--tools]
                                      chat turns with local times, for locators like "S1 @ 20:19".
                                      T is "YYYY-MM-DD HH:MM" or "HH:MM" (= the transcript's last day);
                                      an end time without seconds covers its whole minute;
                                      --redact replaces secret values with [redacted: <what>]

Layout of one doc (docs/doc-module-decisions.md §5):
  <Title>/<Title>.md, <Title>/meta.json, <Title>/assets/, <Title>/_versions/<YYYY-MM-DDTHHMM>.md,
  <Title>/_reviews/
Nothing is ever deleted or replaced without a copy in _versions/ first.

Env: EUREKA_DOC_VAULT (else read from the eureka-stack .env), EUREKA_DOC_STATE (state file),
     EUREKA_DOC_WORK (work folders), EUREKA_REVIEWERS (reviewers file, modules/review/reviewers.json;
     the old name EUREKA_DOC_REVIEWERS still works).
Exit: 0 ok · 1 a check failed (no vault, a bad path, a doc exists, a hit, a failed review) · 2 usage
"""
import argparse
import datetime as dt
import json
import os
import re
import shutil
import signal
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
STANDARDS = os.path.join(ROOT, "modules", "document", "standards")
SKIP_DIRS = {"_versions", "_reviews", "_Archive", ".obsidian", ".git", "node_modules", "assets"}
STOP_WORDS = {"the", "a", "an", "and", "or", "of", "for", "to", "in", "on", "with", "en", "中文", "doc", "guide"}
# A typed title ends in " Guide". Older forms ("— Guide (EN+中文)", "-guide") are turned into it.
TITLE_SUFFIX = {"guide": (re.compile(r"[\s\-–—]*guide(\s*\(EN\+中文\))?$", re.I), " Guide")}

# Writing rules that a script can find (modules/document/standards/writing-rules.md). Report-only.
STYLE_WORDS = {
    "W20": ["utilize", "utilise", "leverage", "leverages", "leveraged", "leveraging", "facilitate",
            "facilitates", "commence", "commences", "myriad", "hence", "furthermore", "regarding"],
    "W23": ["additionally", "crucial", "delve", "delves", "enhance", "enhances", "enhanced", "foster",
            "fosters", "landscape", "pivotal", "robust", "seamless", "seamlessly", "showcase",
            "showcases", "testament", "underscore", "underscores", "vibrant"],
}
STYLE_PHRASES = {
    "W24": r"\b(serves as|serve as|stands as|boasts)\b",
    "W32": r"\bnot (just|only) [^.]{1,60}?,? but\b",
    "W33": r"\b(in order to|it is important to note|it's worth noting|it is worth noting|as you may know|interestingly)\b",
}
WRAPPER_TAGS = ("<command-", "<local-command-", "<task-notification", "<user-prompt-submit-hook", "<bash-")


def fail(msg, code=1, **extra):
    print(json.dumps({"error": msg, **extra}, ensure_ascii=False))
    sys.exit(code)


def env_value(name):
    if os.environ.get(name):
        return os.path.expanduser(os.environ[name])
    path = os.path.join(ROOT, ".env")
    if os.path.exists(path):
        for line in open(path, encoding="utf-8"):
            line = line.strip()
            if line.startswith(name + "="):
                value = re.sub(r"\s+#.*$", "", line.split("=", 1)[1]).strip().strip('"').strip("'")
                if value and "<" not in value:
                    return os.path.expanduser(value)
    return None


def state_path():
    return os.environ.get("EUREKA_DOC_STATE") or os.path.expanduser("~/.claude/eureka-doc-state.json")


def load_state():
    try:
        return json.load(open(state_path(), encoding="utf-8"))
    except (OSError, ValueError):
        return {}


def atomic_write(path, text):
    tmp = f"{path}.tmp-{os.getpid()}"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)


def types():
    if not os.path.isdir(STANDARDS):
        return []
    return sorted(d for d in os.listdir(STANDARDS) if os.path.isfile(os.path.join(STANDARDS, d, "standard.md")))


def clean_title(title, doc_type=None):
    title = re.sub(r"[\x00-\x1f\x7f]", " ", title)
    title = re.sub(r"[/\\:*?\"<>|#^\[\]]", "-", title)
    title = re.sub(r"\s+", " ", title).strip().strip(".").strip()
    if not title:
        fail("the title is empty after removing characters a file name cannot hold", 2)
    if doc_type in TITLE_SUFFIX:
        pattern, suffix = TITLE_SUFFIX[doc_type]
        topic = pattern.sub("", title).strip()
        title = topic + suffix if topic else suffix.strip()
    if len(title) > 120:
        fail(f"the title is longer than 120 characters ({len(title)}); shorten it", 2)
    return title


def words(text):
    return {w for w in re.findall(r"[\w一-鿿]+", text.lower()) if w not in STOP_WORDS and len(w) > 1}


def reviewers_config(required=True):
    path = (os.environ.get("EUREKA_REVIEWERS") or os.environ.get("EUREKA_DOC_REVIEWERS")
            or os.path.join(ROOT, "modules", "review", "reviewers.json"))
    try:
        return json.load(open(path, encoding="utf-8")), path
    except (OSError, ValueError) as e:
        if required:
            fail(f"cannot read reviewers file {path}: {e}")
        return {}, path


def default_pair(reviewers):
    """The default reviewers as review-prep resolves them (EUREKA_REVIEWERS_DEFAULT, then reviewers.json)."""
    import subprocess
    p = subprocess.run([os.path.join(ROOT, "bin", "review-prep"), "--stage-dir", ".", "--show-defaults"],
                       capture_output=True, text=True)
    try:
        return json.loads(p.stdout)["default_reviewers"]
    except (ValueError, KeyError):
        return reviewers.get("default_pair", [])


def cmd_config(_):
    vault = env_value("EUREKA_DOC_VAULT")
    reviewers, _path = reviewers_config(required=False)
    state = load_state()
    print(json.dumps({
        "vault": vault,
        "vault_exists": bool(vault and os.path.isdir(vault)),
        "standards": STANDARDS,
        "types": types(),
        "last": state.get("last", {}),
        "reviewers": sorted(reviewers.get("reviewers", {})),
        "default_pair": default_pair(reviewers),
        "state_file": state_path(),
        "session_id": os.environ.get("CLAUDE_CODE_SESSION_ID"),
    }, ensure_ascii=False, indent=2))


def cmd_remember(a):
    state = load_state()
    last = state.setdefault("last", {})
    if a.type:
        last["type"] = a.type
    if a.destination:
        last["destination"] = os.path.abspath(os.path.expanduser(a.destination))
    os.makedirs(os.path.dirname(state_path()), exist_ok=True)
    atomic_write(state_path(), json.dumps(state, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({"last": last}, ensure_ascii=False))


def stamp():
    return dt.datetime.now().strftime("%Y-%m-%dT%H%M")


def free_path(folder, stem, ext):
    """folder/stem.ext, or folder/stem-2.ext, -3 … when it exists (never overwrite)."""
    target = os.path.join(folder, stem + ext)
    n = 1
    while os.path.exists(target):
        n += 1
        target = os.path.join(folder, f"{stem}-{n}{ext}")
    return target


def cmd_workdir(a):
    import time
    base = os.path.abspath(os.path.expanduser(os.environ.get("EUREKA_DOC_WORK") or "~/.claude/eureka-doc-work"))
    os.makedirs(base, exist_ok=True)
    pruned = []
    if a.prune_days > 0:  # work folders hold chat windows and pasted text: keep them only for a while
        limit = time.time() - a.prune_days * 86400
        for name in os.listdir(base):
            old = os.path.join(base, name)
            if (re.match(r"\d{4}-\d{2}-\d{2}T\d{4}-", name) and os.path.isdir(old) and not os.path.islink(old)
                    and os.path.dirname(os.path.abspath(old)) == base and os.path.getmtime(old) < limit):
                shutil.rmtree(old)
                pruned.append(name)
    path = free_path(base, f"{stamp()}-{clean_title(a.title)[:60]}", "")
    os.makedirs(path)
    print(json.dumps({"workdir": path, "pruned": pruned}, ensure_ascii=False))


def doc_files(dest):
    for base, dirs, files in os.walk(dest):
        dirs[:] = [d for d in dirs if d not in SKIP_DIRS and not d.startswith(".")]
        for f in files:
            if f.endswith(".md") and not f.startswith("_index"):
                yield os.path.join(base, f)


def locate_existing(path):
    """Where an existing doc lives: (dest, title, doc_dir, layout) for a doc folder or a loose .md file."""
    path = os.path.abspath(os.path.expanduser(path))
    if os.path.isdir(path):
        title = os.path.basename(path)
        if not os.path.isfile(os.path.join(path, title + ".md")):
            fail(f"not a doc folder (no {title}.md inside): {path}")
        return os.path.dirname(path), title, path, "folder"
    if not (os.path.isfile(path) and path.endswith(".md")):
        fail(f"no doc at {path}")
    folder, title = os.path.dirname(path), os.path.splitext(os.path.basename(path))[0]
    if os.path.basename(folder) == title:
        return os.path.dirname(folder), title, folder, "folder"
    return folder, title, os.path.join(folder, title), "loose"


def cmd_similar(a):
    dest = os.path.abspath(os.path.expanduser(a.dest))
    if not os.path.isdir(dest):
        fail(f"destination is not a folder: {dest}")
    want = words(clean_title(a.title, a.type))
    hits = []
    for path in doc_files(dest):
        have = words(os.path.splitext(os.path.basename(path))[0])
        common = want & have
        if want and (len(common) >= 2 or len(common) / len(want) >= 0.5):
            hit_dest, title, _doc_dir, layout = locate_existing(path)
            hits.append({"path": path, "existing": path, "title": title, "dest": hit_dest, "layout": layout,
                         "common": sorted(common), "score": round(len(common) / len(want), 2)})
    hits.sort(key=lambda h: (-h["score"], h["path"]))
    print(json.dumps({"similar": hits[: a.limit]}, ensure_ascii=False, indent=2))


def archive(src, doc_dir, dry):
    target = free_path(os.path.join(doc_dir, "_versions"), stamp(), ".md")
    if not dry:
        os.makedirs(os.path.dirname(target), exist_ok=True)
        shutil.copy2(src, target)
    return target


def cmd_prepare(a):
    if a.existing:
        if a.dest or a.title or a.new:
            fail("--existing cannot be combined with --dest, --title or --new", 2)
        dest, title, _doc_dir, _layout = locate_existing(a.existing)
    else:
        if not (a.dest and a.title):
            fail("prepare needs --dest and --title, or --existing", 2)
        dest = os.path.abspath(os.path.expanduser(a.dest))
        if not os.path.isdir(dest):
            fail(f"destination is not a folder: {dest}")
        title = clean_title(a.title, a.type)
        if os.path.basename(dest) == title and os.path.isfile(os.path.join(dest, title + ".md")):
            dest = os.path.dirname(dest)  # --dest named the doc folder itself
    doc_dir = os.path.join(dest, title)
    doc_file = os.path.join(doc_dir, title + ".md")
    loose = os.path.join(dest, title + ".md")
    exists = os.path.isfile(doc_file) or os.path.isfile(loose)
    if a.new and exists:
        fail(f"a doc with this title already exists: {doc_file if os.path.isfile(doc_file) else loose}",
             1, title=title, exists=True)
    archived = None
    if os.path.isfile(doc_file):
        action = "update"
        archived = archive(doc_file, doc_dir, a.dry_run)
    elif os.path.isfile(loose):
        action = "convert"
        archived = archive(loose, doc_dir, a.dry_run)
        if not a.dry_run:
            shutil.move(loose, doc_file)
    else:
        action = "new"
    if not a.dry_run:
        os.makedirs(doc_dir, exist_ok=True)
    typed = None if a.existing or a.title == title else a.title
    print(json.dumps({"action": action, "title": title, "title_typed": typed, "dest": dest, "doc_dir": doc_dir, "doc_file": doc_file,
                      "archived": archived, "dry_run": a.dry_run}, ensure_ascii=False, indent=2))


def newest_version(doc_dir):
    versions = os.path.join(doc_dir, "_versions")
    if not os.path.isdir(versions):
        return None
    files = [os.path.join(versions, f) for f in os.listdir(versions) if f.endswith(".md")]
    return max(files, key=os.path.getmtime) if files else None


def read_bytes(path):
    with open(path, "rb") as f:
        return f.read()


SECRET_NAME = (r"(?i)(?<![A-Za-z0-9])[A-Za-z0-9_-]*(?:password|passwd|pwd|secret|token|"
               r"api[ _-]?key|access[ _-]?key|private[ _-]?key|session[ _-]?id|cookie|authorization|"
               r"app[_-]?key|passphrase|credential|signature)[A-Za-z0-9_-]*")
NOT_SECRET_NAME = re.compile(r"(?i)(?:endpoint|url|uri|path|file|name|type|ttl|lifetime|length|"
                             r"expires?|expiry|arn|id_field|header|policy|rotation)$")
SECRET_PATTERNS = [
    ("aws access key", r"\bAKIA[0-9A-Z]{16}\b"),
    ("github token", r"\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{30,}\b|\bgithub_pat_[A-Za-z0-9_]{40,}"),
    ("slack token", r"\bxox[abprs]-[A-Za-z0-9-]{10,}"),
    ("atlassian token", r"\bATATT[A-Za-z0-9_=-]{20,}"),
    ("api key", r"\bsk-(?:ant-)?[A-Za-z0-9_-]{20,}"),
    ("google api key", r"\bAIza[0-9A-Za-z_-]{30,}"),
    ("stripe key", r"\b[rsp]k_(?:live|test)_[A-Za-z0-9]{16,}"),
    ("gitlab token", r"\bglpat-[A-Za-z0-9_-]{20,}"),
    ("sendgrid key", r"\bSG\.[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{16,}"),
    ("private key", r"-----BEGIN [A-Z ]*PRIVATE KEY(?: BLOCK)?-----"),
    ("password on a command line", r"(?<!\S)-u\s+['\"]?[^\s:'\"]+:[^\s'\"]{6,}"),
    ("jwt", r"\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"),
    ("bearer token", r"\bBearer\s+(?=[A-Za-z0-9._~+/-]*\d)[A-Za-z0-9._~+/-]{20,}=*"),
    ("basic auth", r"\bBasic\s+(?=[A-Za-z0-9+/]*[\d+])[A-Za-z0-9+/]{16,}={0,2}"),
    ("password in a url", r"\b[a-z][a-z0-9+.-]*://[^/\s:@]+:[^@\s/]{3,}@"),
    ("ssn-like number", r"\b\d{3}-\d{2}-\d{4}\b"),
]
FAKE_SSNS = {"123-45-6789", "000-00-0000", "111-11-1111", "999-99-9999"}
ATTRIBUTION_PATTERNS = [
    ("co-author trailer", r"(?i)co-authored-by"),
    ("generated-with line", r"(?i)generated (?:with|by) (?:claude|chatgpt|an? ai\b|ai\b)"),
    ("ai author", r"(?i)\b(?:written|authored|drafted|composed|created|reviewed|edited|prepared) by "
                  r"(?:claude|chatgpt|an? ai\b|the assistant)"),
    ("ai author", r"(?i)\b(?:claude|chatgpt) (?:wrote|drafted|generated|authored)\b"),
    ("ai author", r"(?:作者|撰写|撰稿)\s*[:：]\s*(?:Claude|AI|ChatGPT)"),
    ("robot mark", "\U0001F916"),
]


def secret_value_is_real(value, name="", env_style=False):
    """A labelled value (password: X) counts only when X looks like a secret, not a word or a pointer.
    env_style (NAME_IN_CAPS=value) is stricter: any value of 6+ characters counts unless it is a
    placeholder or a pointer, because .env lines hold real secrets as plain words too."""
    v = value.strip("\"'`,;.)")
    if NOT_SECRET_NAME.search(name.strip("\"' ")):
        return False  # token_endpoint, secret_name, private_key_path: names of things, not secrets
    if len(v) < 6 or v[0] in "<{$[(*" or "(" in v or "|" in v:
        return False
    if re.match(r"(?i)(?:https?://(?![^/\s]*:[^/\s]*@)|urn:|arn:|/|\./|~/)", v):
        return False  # a URL without a password, a URN/ARN, a file path
    if re.search(r"(?i)^(?:your|my|example|sample|dummy|fake|placeholder|replace|insert|todo)[_\- ]"
                 r"|[_\- ](?:here|example|placeholder)$|example|placeholder|dummy", v):
        return False
    if env_style and v.lower() not in {"null", "true", "false", "none", "empty"}:
        return True
    if len(v) < 8 and not (re.search(r"\d", v) and re.search(r"[A-Za-z]", v)):
        return False
    if re.fullmatch(r"[A-Za-z]{12,}", v) and re.search(r"[a-z]", v) and re.search(r"[A-Z]", v[1:]):
        return True  # mixed-case letters only: aBcDeFgHiJkLmNoP
    if len(v) < 20 and re.fullmatch(r"[A-Za-z][a-z]*(?:[-_ ][a-z]+)*", v):  # a word: environment, generated
        return False
    if v.lower() in {"redacted", "changeme", "password", "xxxxxxxx", "********"} or set(v) <= set("x*.-_ "):
        return False
    if re.search(r"(?i)^(?:your|my|example|sample|dummy|fake|placeholder|replace|insert|todo)[_\- ]"
                 r"|[_\- ](?:here|example|placeholder)$|example|placeholder|dummy", v):
        return False
    return bool(re.search(r"\d", v) and re.search(r"[A-Za-z]", v)) or len(v) >= 20


def scan(text):
    """Every secret or attribution match in text: [(kind, what, start, end)]."""
    hits = []
    for name, pat in SECRET_PATTERNS:
        for m in re.finditer(pat, text):
            if name == "ssn-like number" and m.group(0) in FAKE_SSNS:
                continue
            hits.append(("secret", name, m.start(), m.end()))
    label = "(?i)(" + SECRET_NAME[len("(?i)"):] + r""")["']?\s*(=>|[:=]|\s(?:is|was)\s)\s*"""
    for m in re.finditer(label + r"""(["'])([^"'\n]{1,200})\3""", text):  # quoted, may hold spaces
        if secret_value_is_real(m.group(4), m.group(1)):
            hits.append(("secret", "password or secret value", m.start(4), m.end(4)))
    for m in re.finditer(label + r"""(?!["'])([^\s"'`,;]+)""", text):
        env = m.group(2) == "=" and re.fullmatch(r"[A-Z0-9_]+", m.group(1)) is not None
        if secret_value_is_real(m.group(3), m.group(1), env):
            hits.append(("secret", "password or secret value", m.start(3), m.end(3)))
    for name, pat in ATTRIBUTION_PATTERNS:
        for m in re.finditer(pat, text):
            hits.append(("attribution", name, m.start(), m.end()))
    return hits


def redact(text):
    """Replace every secret with [redacted: <what>]; overlapping matches become one replacement over
    their whole union, so no part of a secret stays visible. Returns (text, replacements)."""
    spans = sorted((a, b, name) for kind, name, a, b in scan(text) if kind == "secret")
    merged = []
    for a, b, name in spans:
        if merged and a < merged[-1][1]:
            merged[-1][1] = max(merged[-1][1], b)
            if name not in merged[-1][2]:
                merged[-1][2].append(name)
        else:
            merged.append([a, b, [name]])
    for a, b, names in reversed(merged):
        text = text[:a] + f"[redacted: {', '.join(names)}]" + text[b:]
    return text, len(merged)


def describe(text, base):
    out = []
    for kind, name, a, b in scan(text):
        v = text[a:b]
        line = base + text.count("\n", 0, a)
        out.append({"line": line, "kind": kind, "what": name,
                    "match": v if kind == "attribution" else f"{v[:4]}…({len(v)} chars)"})
    return out


def style_warnings(text):
    """Report-only findings for the writing rules marked (checked). Code blocks and inline code are skipped."""
    out, in_code = [], False
    for n, line in enumerate(text.splitlines(), 1):
        if line.lstrip().startswith("```"):
            in_code = not in_code
            continue
        if in_code or line.lstrip().startswith(("<!--", "|---")):
            continue
        prose = re.sub(r"`[^`]*`", "`x`", line)
        prose = re.sub(r"\[\[[^\]]*\]\]|\]\([^)]*\)|https?://\S+", " ", prose)
        prose = re.sub(r'"[^"]*?([.!?]?)"|“[^”]*?([.!?]?)”', lambda m: '"q' + (m.group(1) or m.group(2) or "") + '"', prose)  # quoted text is an example, not our wording
        low = prose.lower()
        for rule, ws in STYLE_WORDS.items():
            for w in ws:
                if re.search(r"\b" + re.escape(w) + r"\b", low):
                    out.append({"rule": rule, "line": n, "text": w})
        for rule, pat in STYLE_PHRASES.items():
            m = re.search(pat, low)
            if m:
                out.append({"rule": rule, "line": n, "text": m.group(0)})
        if prose.lstrip().startswith(("#", "|")):
            continue  # headings and table cells hold fixed formats ("Built — merged", "<date> — <title>")
        for m in re.finditer(r"(\S+) [—–] (\S+)", prose):
            tail = prose[m.end(1):].strip()
            if re.fullmatch(r"[—–] [A-Z][\w.-]*[.。]?( / .*)?", tail) or re.match(r"\d", m.group(2)) \
                    or re.match(r"\s*[-*]?\s*\*\*[^*]*$", prose[:m.start()]):
                continue  # the fixed owner form "… — Daniel", or a range
            out.append({"rule": "W40", "line": n, "text": m.group(0)[:60]})
        for sent in re.split(r"(?<=[.!?])[\"”*]*\s+|\*\*[^*]+[.:]\*\*\s*", prose):  # a bold lead-in ends a sentence
            count = len(re.findall(r"[A-Za-z0-9][\w'’-]*", sent))
            if count > 25:
                out.append({"rule": "W10", "line": n, "text": f"{count} words: {sent.strip()[:50]}…"})
    return out


def scan_file(path):
    raw = open(path, encoding="utf-8", errors="replace").read()
    if path.endswith(".json"):
        try:
            data = json.loads(raw)
        except ValueError:
            data = None
        if data is not None:
            hits = []

            def walk(node, where):
                if isinstance(node, str):
                    for h in describe(node, 1):
                        h["line"] = f"{where} line {h['line']}"
                        hits.append(h)
                elif isinstance(node, dict):
                    for k, v in node.items():
                        if isinstance(v, str):  # keep the key: {"DB_PASSWORD": "…"} is a labelled value
                            for h in describe(f"{k}: {json.dumps(v, ensure_ascii=False)}", 1):
                                h["line"] = f"{where}.{k}"
                                hits.append(h)
                        else:
                            walk(v, f"{where}.{k}")
                elif isinstance(node, list):
                    for i, v in enumerate(node):
                        walk(v, f"{where}[{i}]")

            walk(data, "$")
            return hits
    return describe(raw, 1)


def cmd_check(a):
    a.file = os.path.abspath(os.path.expanduser(a.file))
    if not os.path.isfile(a.file):
        fail(f"file not found: {a.file}")
    hits = scan_file(a.file)
    style = [] if a.file.endswith(".json") else style_warnings(open(a.file, encoding="utf-8", errors="replace").read())
    print(json.dumps({"file": a.file, "clean": not hits, "hits": hits, "style": style}, ensure_ascii=False, indent=2))
    sys.exit(1 if hits else 0)


def cmd_redact(a):
    a.input = os.path.abspath(os.path.expanduser(a.input))
    a.output = os.path.abspath(os.path.expanduser(a.output))
    if not os.path.isfile(a.input):
        fail(f"file not found: {a.input}")
    text, n = redact(open(a.input, encoding="utf-8", errors="replace").read())
    atomic_write(a.output, text)
    print(json.dumps({"output": a.output, "redacted": n}, ensure_ascii=False))


def checked_draft(src, accept_hits):
    """The draft's text, after the secret and attribution check; fails without writing anything."""
    if not os.path.isfile(src):
        fail(f"draft not found: {src}")
    new = read_bytes(src)
    if not new.strip():
        fail(f"the draft is empty; nothing was written: {src}")
    try:
        text = new.decode("utf-8")
    except UnicodeDecodeError as e:
        fail(f"the draft is not UTF-8; nothing was written: {e}")
    hits = describe(text, 1)
    if hits and not accept_hits:
        fail("the draft has possible secrets or AI attribution; nothing was written. Remove them, or pass "
             "--accept-hits when each hit is a false positive", 1, hits=hits)
    return new, text, hits


def write_owned_file(a):
    path = os.path.abspath(os.path.expanduser(a.file))
    src = os.path.abspath(os.path.expanduser(a.input))
    if not os.path.isdir(os.path.dirname(path)):
        fail(f"the folder of --file does not exist: {os.path.dirname(path)}")
    if os.path.isdir(path):
        fail(f"--file is a folder: {path}", 2)
    new, text, hits = checked_draft(src, a.accept_hits)
    if os.path.exists(path):
        if read_bytes(path) == new:
            os.chmod(path, 0o600)       # the file is private whoever made it
            print(json.dumps({"doc_file": path, "changed": False, "archived": None}, ensure_ascii=False))
            return
        fail(f"{path} exists and holds other text; nothing was written. Give a new path: --file never "
             "replaces a file", 1)
    tmp = f"{path}.tmp-{os.getpid()}-{os.urandom(4).hex()}"
    try:
        with os.fdopen(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w", encoding="utf-8") as f:
            f.write(text)
            f.flush()
            os.fsync(f.fileno())
        os.link(tmp, path)          # fails when another writer made the file meanwhile: never replace
    except FileExistsError:
        fail(f"{path} appeared while writing; nothing was replaced. Give a new path", 1)
    except OSError as e:
        fail(f"could not write {path}: {e}; nothing was replaced", 1)
    finally:
        if os.path.exists(tmp):
            os.remove(tmp)
    print(json.dumps({"doc_file": path, "changed": True, "archived": None,
                      "accepted_hits": hits if a.accept_hits else [],
                      "style": style_warnings(text)}, ensure_ascii=False))


def cmd_write(a):
    if bool(a.file) == bool(a.doc_file):
        fail("give exactly one of --doc-file (a doc in its own folder) or --file (a file the caller owns)", 2)
    if a.file:
        return write_owned_file(a)
    doc_file = os.path.abspath(os.path.expanduser(a.doc_file))
    src = os.path.abspath(os.path.expanduser(a.input))
    doc_dir = os.path.dirname(doc_file)
    if os.path.basename(doc_dir) + ".md" != os.path.basename(doc_file):
        fail(f"not a doc file inside its own folder (<Title>/<Title>.md): {doc_file}; run prepare first", 2)
    if not os.path.isdir(doc_dir):
        fail(f"doc folder does not exist: {doc_dir}; run prepare first")
    new, text, hits = checked_draft(src, a.accept_hits)
    archived = None
    if os.path.isfile(doc_file):
        old = read_bytes(doc_file)
        if old == new:
            print(json.dumps({"doc_file": doc_file, "changed": False, "archived": None}, ensure_ascii=False))
            return
        last = newest_version(doc_dir)
        if not (last and read_bytes(last) == old):  # prepare may have copied this text already
            archived = archive(doc_file, doc_dir, False)
    os.makedirs(os.path.join(doc_dir, "assets"), exist_ok=True)
    atomic_write(doc_file, text)
    print(json.dumps({"doc_file": doc_file, "changed": True, "archived": archived,
                      "accepted_hits": hits if a.accept_hits else [],
                      "style": style_warnings(text)}, ensure_ascii=False))


def cmd_wait(a):
    import time
    end = time.time() + a.max
    while not os.path.exists(a.file):
        if time.time() >= end:
            fail(f"still waiting after {a.max} s: {a.file}; run wait again", 1, done=False)
        time.sleep(5)
    print(json.dumps({"file": a.file, "done": True, "content": open(a.file, encoding="utf-8", errors="replace").read().strip()}))


def cmd_meta(a):
    doc_dir = os.path.abspath(os.path.expanduser(a.doc_dir))
    if not os.path.isdir(doc_dir):
        fail(f"doc folder does not exist: {doc_dir}")
    path = os.path.join(doc_dir, "meta.json")
    meta = {}
    if os.path.exists(path):
        try:
            meta = json.load(open(path, encoding="utf-8"))
        except ValueError as e:
            fail(f"meta.json does not parse; fix it by hand first, nothing was changed: {e}", 1, meta=path)
        if not isinstance(meta, dict):
            fail("meta.json is not a JSON object; fix it by hand first, nothing was changed", 1, meta=path)
    meta["type"] = a.type
    meta["composed"] = dt.datetime.now().astimezone().isoformat(timespec="minutes")
    if a.source_file:
        try:
            raw = open(os.path.expanduser(a.source_file), encoding="utf-8").read().strip()
            # A doc-write result (its JSON line, maybe after the text block) holds "sources".
            data = json.loads(raw.splitlines()[-1]) if raw.startswith("RESULT") else json.loads(raw)
        except (OSError, ValueError, IndexError) as e:
            fail(f"--source-file cannot be read as JSON: {e}", 2)
        if isinstance(data, dict):
            data = data.get("sources")
        if not isinstance(data, list):
            fail("--source-file must hold a JSON list, or a doc-write result with a sources list", 2)
        # A copy is a work-folder file, not a source: never record it.
        meta["sources"] = [{k: v for k, v in s.items() if k != "copy"} if isinstance(s, dict) else s for s in data]
    elif a.source:
        try:
            meta["sources"] = [json.loads(s) for s in a.source]
        except ValueError as e:
            fail(f"--source is not JSON: {e}", 2)

    def parse(item, flag):
        if "=" not in item:
            fail(f"{flag} needs KEY=JSON: {item}", 2)
        key, raw = item.split("=", 1)
        try:
            return key, json.loads(raw)
        except ValueError as e:
            if re.match(r"\s*(?:[\[{\"\d-]|true\b|false\b|null\b)", raw):
                fail(f"{flag} {key}: the value looks like JSON but does not parse: {e}", 2)
            return key, raw

    for item in a.set or []:
        key, value = parse(item, "--set")
        meta[key] = value
    for item in a.add or []:
        key, value = parse(item, "--add")
        current = meta.get(key, [])
        if not isinstance(current, list):
            fail(f"--add needs a list field, but {key} is not a list", 2)
        meta[key] = current + (value if isinstance(value, list) else [value])
    meta.setdefault("published", [])
    atomic_write(path, json.dumps(meta, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({"meta": path, "fields": sorted(meta)}, ensure_ascii=False))


def config_dirs():
    dirs = [os.environ.get("CLAUDE_CONFIG_DIR"), "~/.claude-personal", "~/.claude"]
    seen, out = set(), []
    for d in dirs:
        if d:
            d = os.path.expanduser(d)
            if d not in seen:
                seen.add(d)
                out.append(d)
    return out


def local_time(ts):
    try:
        return dt.datetime.fromisoformat(ts.replace("Z", "+00:00")).astimezone()
    except (AttributeError, ValueError):
        return None


def tool_lines(o):
    """Tool calls (name and their main argument) and failed tool results, as short text lines."""
    content = (o.get("message") or {}).get("content")
    if not isinstance(content, list):
        return
    for c in content:
        if not isinstance(c, dict):
            continue
        if c.get("type") == "tool_use":
            inp = c.get("input") or {}
            arg = next((inp[k] for k in ("skill", "command", "file_path", "description", "query", "pattern")
                        if isinstance(inp.get(k), str)), "")
            yield ("%s %s" % (c.get("name", "?"), " ".join(arg.split()))).strip()[:400]
        elif c.get("type") == "tool_result" and c.get("is_error"):
            body = c.get("content")
            if isinstance(body, list):
                body = " ".join(x.get("text", "") for x in body if isinstance(x, dict))
            yield ("ERROR " + " ".join(str(body or "").split()))[:400]


def turns_of(path, roles=("user",), tools=False):
    for line in open(path, encoding="utf-8", errors="replace"):
        try:
            o = json.loads(line)
        except ValueError:
            continue
        role = o.get("type")
        if o.get("isMeta") or o.get("isSidechain"):
            continue
        if tools and role in ("user", "assistant"):
            when = local_time(o.get("timestamp"))
            for t in tool_lines(o):
                if when:
                    yield when, "tool", t
        if role not in roles:
            continue
        content = (o.get("message") or {}).get("content")
        if isinstance(content, list):
            if any(isinstance(c, dict) and c.get("type") == "tool_result" for c in content):
                continue
            content = " ".join(c.get("text", "") for c in content if isinstance(c, dict) and c.get("type") == "text")
        if not isinstance(content, str):
            continue
        text = re.sub(r"<system-reminder>.*?</system-reminder>", "", content, flags=re.S).strip()
        cmd = re.search(r"<command-name>([^<]+)</command-name>", text)
        if cmd:     # a typed slash command: keep it as the user's turn, "/eureka:fix <its arguments>"
            args = re.search(r"<command-args>(.*?)</command-args>", text, re.S)
            text = (cmd.group(1).strip() + " " + (args.group(1).strip() if args else "")).strip()
        if not text or text.startswith(WRAPPER_TAGS) or text.startswith("This session is being continued"):
            continue
        when = local_time(o.get("timestamp"))
        if when:
            yield when, role, text


def transcript_info(path, guessed):
    times = [t for t, _r, _x in turns_of(path)]
    sid = os.path.splitext(os.path.basename(path))[0]
    return {"transcript": path, "session": sid, "session_short": sid[:8], "guessed": guessed,
            "first": times[0].isoformat(timespec="minutes") if times else None,
            "last": times[-1].isoformat(timespec="minutes") if times else None,
            "timezone": dt.datetime.now().astimezone().tzname(), "user_turns": len(times)}


def parse_when(value, last_day, flag):
    """'YYYY-MM-DD HH:MM[:SS]' / 'YYYY-MM-DDTHH:MM[+offset]' / 'H:MM' (= last_day) → aware local datetime.
    An end time (--until) without seconds covers its whole minute, so 'until 20:19' keeps 20:19:45."""
    v = value.strip()
    m = re.fullmatch(r"(\d{1,2}):(\d{2})", v)
    try:
        if m:
            when = dt.datetime.combine(last_day, dt.time(int(m.group(1)), int(m.group(2))))
        else:
            when = dt.datetime.fromisoformat(v.replace(" ", "T", 1).replace("Z", "+00:00"))
    except ValueError:
        fail(f"{flag} is not a time: {value!r} (use 'YYYY-MM-DD HH:MM' or 'HH:MM')", 2)
    has_seconds = bool(re.search(r"\d{1,2}:\d{2}:\d{2}", v))
    if flag == "--until" and not has_seconds:
        when = when.replace(second=59, microsecond=999999)
    return when.astimezone(), bool(m)


def cmd_chat(a):
    if a.chat_cmd == "locate":
        sid = a.session or os.environ.get("CLAUDE_CODE_SESSION_ID")
        if sid:
            for base in config_dirs():
                folder = os.path.join(base, "projects")
                if os.path.isdir(folder):
                    for proj in os.listdir(folder):
                        path = os.path.join(folder, proj, sid + ".jsonl")
                        if os.path.isfile(path):
                            print(json.dumps(transcript_info(path, False), ensure_ascii=False, indent=2))
                            return
            if a.session:
                fail(f"no transcript for session {sid}")
        slug = re.sub(r"[^A-Za-z0-9]", "-", os.path.abspath(a.cwd or os.getcwd()))
        found = []
        for base in config_dirs():
            folder = os.path.join(base, "projects", slug)
            if os.path.isdir(folder):
                found += [os.path.join(folder, f) for f in os.listdir(folder) if f.endswith(".jsonl")]
        if not found:
            fail(f"no transcript found for {a.cwd or os.getcwd()}")
        found.sort(key=os.path.getmtime, reverse=True)
        info = transcript_info(found[0], True)
        info["candidates"] = [transcript_info(p, True) for p in found[:5]]
        print(json.dumps(info, ensure_ascii=False, indent=2))
        return
    a.transcript = os.path.abspath(os.path.expanduser(a.transcript))
    if not os.path.isfile(a.transcript):
        fail(f"transcript not found: {a.transcript}")
    roles = ("user", "assistant") if a.role == "all" else ("user",)
    all_turns = list(turns_of(a.transcript, roles, tools=a.tools))
    last_day = all_turns[-1][0].date() if all_turns else dt.date.today()
    since = until = None
    since_bare = False
    if a.since:
        since, since_bare = parse_when(a.since, last_day, "--since")
    if a.until:
        until, bare = parse_when(a.until, last_day, "--until")
        if since and until < since:  # 23:00–01:00 crosses midnight
            if bare and since_bare:
                since -= dt.timedelta(days=1)
            elif bare:
                until += dt.timedelta(days=1)
            else:
                fail("--until is before --since", 2)
    turns = []
    redacted = 0
    for when, role, text in all_turns:
        if (since and when < since) or (until and when > until):
            continue
        if a.grep and a.grep.lower() not in text.lower():
            continue
        if a.redact:
            text, n = redact(text)
            redacted += n
        short = text if len(text) <= a.max_chars else text[: a.max_chars] + " …"
        turns.append({"at": when.strftime("%Y-%m-%d %H:%M %Z"), "role": {"assistant": "agent"}.get(role, role),
                      "cut": len(text) > a.max_chars, "text": short})
    out = {"turns": turns}
    if a.redact:
        out["redacted"] = redacted
    print(json.dumps(out, ensure_ascii=False, indent=2))


def main():
    p = argparse.ArgumentParser(prog="doc-store", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    sub.add_parser("config")
    r = sub.add_parser("remember")
    r.add_argument("--type")
    r.add_argument("--destination")
    w = sub.add_parser("workdir")
    w.add_argument("--title", required=True)
    w.add_argument("--prune-days", type=int, default=14)
    s = sub.add_parser("similar")
    s.add_argument("--dest", required=True)
    s.add_argument("--title", required=True)
    s.add_argument("--type")
    s.add_argument("--limit", type=int, default=10)
    pr = sub.add_parser("prepare")
    pr.add_argument("--dest")
    pr.add_argument("--title")
    pr.add_argument("--type")
    pr.add_argument("--existing")
    pr.add_argument("--new", action="store_true")
    pr.add_argument("--dry-run", action="store_true")
    wr = sub.add_parser("write")
    wr.add_argument("--doc-file")
    wr.add_argument("--file")
    wr.add_argument("--input", required=True)
    wr.add_argument("--accept-hits", action="store_true")
    ck = sub.add_parser("check")
    ck.add_argument("--file", required=True)
    rd = sub.add_parser("redact")
    rd.add_argument("--input", required=True)
    rd.add_argument("--output", required=True)
    wt = sub.add_parser("wait")
    wt.add_argument("--file", required=True)
    wt.add_argument("--max", type=int, default=540)
    m = sub.add_parser("meta", description="Write or update <doc-dir>/meta.json. Example: doc-store meta "
                       "--doc-dir D --type guide --source-file W/write-result.json --set topic_status=Built "
                       "--set 'how_sure=[{\"part\":\"all\",\"level\":\"High\",\"reason\":\"read the code\"}]' "
                       "--set last_checked=2026-12-08 --set 'languages=[\"en\"]' --set 'omitted=[]'")
    m.add_argument("--doc-dir", required=True, help="the doc folder (from prepare)")
    m.add_argument("--type", required=True, help="the doc type")
    m.add_argument("--source", action="append", help="one source as a JSON object (repeat)")
    m.add_argument("--source-file", help="a JSON list of sources, or doc-write's JSON result line saved to a file; copy fields are dropped")
    m.add_argument("--set", action="append", help="KEY=VALUE; VALUE is JSON when it parses, else a string (repeat)")
    m.add_argument("--add", action="append", help="KEY=JSON: append to a list field, e.g. reviews (repeat)")
    c = sub.add_parser("chat")
    csub = c.add_subparsers(dest="chat_cmd", required=True)
    cl = csub.add_parser("locate")
    cl.add_argument("--cwd")
    cl.add_argument("--session")
    ct = csub.add_parser("turns")
    ct.add_argument("--transcript", required=True)
    ct.add_argument("--grep")
    ct.add_argument("--since")
    ct.add_argument("--until")
    ct.add_argument("--role", choices=["user", "all"], default="user")
    ct.add_argument("--tools", action="store_true",
                    help="also list tool calls (name and main argument) and failed tool results, role 'tool'")
    ct.add_argument("--max-chars", type=int, default=300)
    ct.add_argument("--redact", action="store_true")
    a = p.parse_args()
    {"config": cmd_config, "remember": cmd_remember, "workdir": cmd_workdir, "similar": cmd_similar,
     "prepare": cmd_prepare, "write": cmd_write, "check": cmd_check, "redact": cmd_redact, "wait": cmd_wait, "meta": cmd_meta, "chat": cmd_chat}[a.cmd](a)


if __name__ == "__main__":
    main()
