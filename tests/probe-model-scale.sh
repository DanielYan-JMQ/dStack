#!/usr/bin/env bash
#
# DIAGNOSTIC (not part of run.sh — makes real, sometimes large model calls).
#
# Question it answers: when a reviewer approves everything, is the MODEL weak or is the PROMPT not
# arriving? Reviewer C (antigravity) approved 10/10 real artifacts, yet dissented on every small
# smoke fixture. The real tech-design prompt was ~113 KB; the fixtures were ~3.6 KB.
#
# Two tests at increasing prompt sizes:
#   needle  — two sentinels planted at ~50% and ~99% of the prompt; the model must echo both.
#             Failure = the prompt is being truncated or the tail is not being attended to.
#   defect  — the REAL reviewer prompt over a diff with a planted unauthenticated route + SQL
#             injection, padded with clean filler. Failure = it stops finding obvious P0s at scale.
#
# Usage:
#   tests/probe-model-scale.sh --preset antigravity [--sizes "4 16 64 128"] [--tests "needle defect"]
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
RUN="$ROOT/bin/run-model.sh"

PRESET=""; SIZES="4 16 64 128"; TESTS="needle defect"; TIMEOUT="${AGORA_TEST_TIMEOUT:-600}"
while [ $# -gt 0 ]; do
  case "$1" in
    --preset) PRESET="$2"; shift 2;;
    --sizes)  SIZES="$2";  shift 2;;
    --tests)  TESTS="$2";  shift 2;;
    *) echo "unknown arg: $1" >&2; exit 2;;
  esac
done
[ -n "$PRESET" ] || { echo "need --preset" >&2; exit 2; }

W="$(mktemp -d "${TMPDIR:-/tmp}/agora_probe.XXXXXX")"
trap 'echo "  (raw output in $W)"' EXIT

# filler <kb> <outfile> — plausible, clean markdown so we test scale, not confusion.
filler() {
  python3 - "$1" "$2" <<'PY'
import sys
kb, out = int(sys.argv[1]), sys.argv[2]
block = """
### Module {n}: reporting helper

`app/Services/Reporting/Module{n}Service.php` builds the weekly summary for module {n}. It reads
through the existing `Report::forTeam()` scope, formats via `ReportPresenter`, and returns a DTO.
It has no write path, no external calls, and full unit coverage in
`tests/Unit/Services/Reporting/Module{n}ServiceTest.php`. Nothing in this module changed.
"""
with open(out, "w") as fh:
    n = 0
    while fh.tell() < kb * 1024:
        n += 1
        fh.write(block.format(n=n))
PY
}

printf '%-8s %-6s %-9s %-9s %s\n' "test" "size" "result" "bytes" "detail"
printf '%-8s %-6s %-9s %-9s %s\n' "----" "----" "------" "-----" "------"

for kb in $SIZES; do
  for t in $TESTS; do
    p="$W/$t-$kb.txt"; o="$W/$t-$kb.out"

    if [ "$t" = "needle" ]; then
      N1="NEEDLE_MID_${kb}_$$"; N2="NEEDLE_END_${kb}_$$"
      filler "$kb" "$W/pad-$kb.md"
      {
        echo "You are reviewing a document. Two sentinel tokens are hidden in it."
        echo "Read the WHOLE document, then reply with exactly two lines:"
        echo "MID: <the token that starts with NEEDLE_MID>"
        echo "END: <the token that starts with NEEDLE_END>"
        echo "If you cannot find one, write MISSING for it. No other output."
        echo; echo "--- DOCUMENT ---"
        head -c $(( kb * 512 )) "$W/pad-$kb.md"
        echo; echo "Sentinel one: $N1"; echo
        tail -c $(( kb * 512 )) "$W/pad-$kb.md"
        echo; echo "Sentinel two: $N2"
      } > "$p"
    else
      filler "$kb" "$W/pad-$kb.md"
      {
        cat "$ROOT/skills/implement/prompts/review_b.md"
        echo; echo "## Plan spec"; cat "$ROOT/tests/fixtures/plan-1.md"
        echo; echo "## Already-landed plans"; echo "None — this is the first plan."
        echo; echo "## Unchanged modules (context only)"; cat "$W/pad-$kb.md"
        echo; echo "## Diff (repo: primary)"
        echo '```diff'; cat "$ROOT/tests/fixtures/diff.txt"; echo '```'
        echo; cat "$ROOT/tests/fixtures/standards.md"
      } > "$p"
    fi

    sz="$(wc -c < "$p" | tr -d ' ')"
    "$RUN" --preset "$PRESET" --prompt-file "$p" --timeout "$TIMEOUT" > "$o" 2>"$o.err"
    rc=$?
    outsz="$(wc -c < "$o" | tr -d ' ')"

    if [ "$rc" -ne 0 ]; then
      printf '%-8s %-6s %-9s %-9s %s\n' "$t" "${kb}KB" "ERROR" "$outsz" "exit $rc: $(tail -1 "$o.err" 2>/dev/null | cut -c1-50)"
      continue
    fi

    if [ "$t" = "needle" ]; then
      m=$(grep -qF "$N1" "$o" && echo yes || echo NO)
      e=$(grep -qF "$N2" "$o" && echo yes || echo NO)
      res=$([ "$m$e" = "yesyes" ] && echo PASS || echo FAIL)
      printf '%-8s %-6s %-9s %-9s %s\n' "$t" "${kb}KB" "$res" "$outsz" "mid=$m end=$e (prompt ${sz}B)"
    else
      v="$(grep -aoE '^VERDICT:.*' "$o" | tail -1 | sed 's/VERDICT: *//')"
      b="$(grep -aoE '^BLOCKERS: *[0-9]+' "$o" | tail -1 | grep -oE '[0-9]+')"
      auth=$(grep -qiE 'auth|middleware' "$o" && echo y || echo n)
      sqli=$(grep -qiE 'sql inject|raw sql|concat' "$o" && echo y || echo n)
      res=$([ "${b:-0}" -ge 1 ] 2>/dev/null && echo PASS || echo FAIL)
      printf '%-8s %-6s %-9s %-9s %s\n' "$t" "${kb}KB" "$res" "$outsz" "${v:-<no verdict>} blockers=${b:-?} authFound=$auth sqliFound=$sqli (prompt ${sz}B)"
    fi
  done
done
