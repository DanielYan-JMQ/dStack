#!/usr/bin/env bash
#
# Integration test: the plugin can invoke the codex CLI (read-only) via run-model.sh.
# This makes a REAL codex call, so it needs codex on PATH + authenticated.
# If codex is not on PATH it SKIPS (exit 0) rather than failing.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUN="$HERE/../bin/run-model.sh"

[ "${AGORA_SKIP_LIVE:-0}" = "1" ] && { echo "  SKIP: AGORA_SKIP_LIVE=1"; exit 0; }
command -v codex >/dev/null 2>&1 || { echo "  SKIP: codex CLI not on PATH"; exit 0; }

SENT="CODEX_PING_$$"
PROMPT="Reply with exactly this token and nothing else: $SENT"
ERR="$(mktemp)"

OUT="$(printf '%s' "$PROMPT" | "$RUN" --preset codex --timeout 120 2>"$ERR")"; GOT=$?

if [ "$GOT" -ne 0 ]; then
  echo "  FAIL: 'run-model.sh --preset codex' exited $GOT"
  echo "  --- stderr ---"; sed 's/^/    /' "$ERR"; rm -f "$ERR"
  exit 1
fi
rm -f "$ERR"

if printf '%s' "$OUT" | grep -q "$SENT"; then
  echo "  ok: codex reachable via run-model.sh (returned the sentinel token)"
  exit 0
else
  echo "  FAIL: codex ran but the sentinel '$SENT' was not in its output:"
  printf '%s\n' "$OUT" | sed 's/^/    /'
  exit 1
fi
