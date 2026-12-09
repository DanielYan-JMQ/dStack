#!/usr/bin/env bash
#
# Integration test: the plugin can invoke a Gemini model via run-model.sh using the `antigravity`
# preset, which drives `agy` (Antigravity) in read-only mode (--mode plan) and passes the prompt
# through the {prompt_file} placeholder. Makes a REAL agy call — needs `agy` on PATH + authenticated.
# Skips if `agy` is absent.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUN="$HERE/../bin/run-model.sh"

[ "${AGORA_SKIP_LIVE:-0}" = "1" ] && { echo "  SKIP: AGORA_SKIP_LIVE=1"; exit 0; }
command -v agy >/dev/null 2>&1 || { echo "  SKIP: agy (Antigravity) CLI not on PATH"; exit 0; }

SENT="ANTIGRAVITY_PING_$$"
PROMPT="Reply with exactly this token and nothing else: $SENT"
ERR="$(mktemp)"

OUT="$(printf '%s' "$PROMPT" | "$RUN" --preset antigravity 2>"$ERR")"; GOT=$?

if [ "$GOT" -ne 0 ]; then
  echo "  FAIL: 'run-model.sh --preset antigravity' exited $GOT"
  echo "  --- stderr ---"; sed 's/^/    /' "$ERR"; rm -f "$ERR"
  exit 1
fi
rm -f "$ERR"

if printf '%s' "$OUT" | grep -q "$SENT"; then
  echo "  ok: antigravity (agy) reachable via run-model.sh (returned the sentinel token)"
  exit 0
else
  echo "  FAIL: antigravity ran but the sentinel '$SENT' was not in its output:"
  printf '%s\n' "$OUT" | sed 's/^/    /'
  exit 1
fi
