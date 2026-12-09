#!/usr/bin/env bash
#
# codex-review.sh — pipe a review prompt to Codex as an independent, read-only outside reviewer.
#
# This is the ONE place the Codex CLI invocation lives (mirrors Agora's read-only `codex`
# preset). Keep model/flags here so the SKILL.md body and prompts stay tool-agnostic.
#
# Usage:
#   codex-review.sh <prompt-file>     # read the assembled prompt from a file
#   codex-review.sh < prompt.txt      # or read it from stdin
#
# Env:
#   CODEX_REVIEW_MODEL   override the model (default: gpt-6-astra)
#   CODEX_REVIEW_EFFORT  override the reasoning effort (default: high)
#
# Read-only: `--sandbox read-only` lets Codex read the repo but never write to it.
#
# TODO(v2): a `--with gemini` branch for a second-model opinion would go here.
set -euo pipefail

MODEL="${CODEX_REVIEW_MODEL:-gpt-6-astra}"
EFFORT="${CODEX_REVIEW_EFFORT:-high}"

# Worker rules first (modules/worker/worker.md), as run-model.sh does for every other model call.
# EUREKA_WORKER_RULES=0 skips them. A prompt whose first line is the marker is sent unchanged.
SELF="$(python3 -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "${BASH_SOURCE[0]}")"
WORKER_FILE="${EUREKA_WORKER_FILE:-$(dirname "$SELF")/../../../modules/worker/worker.md}"

if [[ $# -ge 1 ]]; then
  if [[ ! -f "$1" ]]; then
    echo "codex-review.sh: prompt file not found: $1" >&2
    exit 1
  fi
  PROMPT="$(cat "$1")"
else
  PROMPT="$(cat)"   # No file argument: read the prompt from stdin.
fi

[[ -n "$PROMPT" ]] || { echo "codex-review.sh: the prompt is empty" >&2; exit 1; }
if [[ "${EUREKA_WORKER_RULES:-1}" != "0" && "${PROMPT%%$'\n'*}" != "<!-- eureka:worker-rules -->" ]]; then
  [[ "$(head -n 1 "$WORKER_FILE" 2>/dev/null)" == "<!-- eureka:worker-rules -->" ]] || {
    echo "codex-review.sh: worker rules missing, or not starting with the marker: $WORKER_FILE" >&2; exit 1; }
  PROMPT="$(cat "$WORKER_FILE")"$'\n\n---\n\n'"$PROMPT"
fi

printf '%s\n' "$PROMPT" | exec codex exec --skip-git-repo-check --sandbox read-only --model "$MODEL" -c "model_reasoning_effort=$EFFORT"
