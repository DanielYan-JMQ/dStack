"""dc-to-text.py <file.dc.html> — write <file>.txt with the visible text of a Design-canvas screen.

One text run per line, in document order; quoted strings from the screen's logic script follow
under '-- strings in logic --', because screen states (e.g. a smart link page's five states) live there.
"""
import html, re, sys

src = sys.argv[1]
s = open(src, encoding="utf-8").read()
s = re.sub(r"(?s)<helmet>.*?</helmet>", "", s)
logic = "\n".join(re.findall(r"(?s)<script[^>]*text/x-dc[^>]*>(.*?)</script>", s))
body = re.sub(r"(?s)<script.*?</script>", "", s)
lines = [l.strip() for l in html.unescape(re.sub(r"<[^>]+>", "\n", body)).splitlines() if l.strip()]
strings = [x for x in re.findall(r"['\"]([A-Z][^'\"]{5,})['\"]", logic) if not re.match(r"^M[\d. ]", x)]
with open(src + ".txt", "w", encoding="utf-8") as fh:
    fh.write("\n".join(lines))
    if strings:
        fh.write("\n\n-- strings in logic --\n" + "\n".join(strings))
    fh.write("\n")
