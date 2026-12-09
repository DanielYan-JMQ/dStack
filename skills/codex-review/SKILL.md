---
name: codex-review
description: Use when you want an independent outside review from Codex (OpenAI gpt-6-astra, read-only) rather than reviewing an artifact yourself — a second-model opinion on an Agora SDLC artifact (requirement / tech-design / implement / verify) or a Superpowers artifact (spec / plan / implementation). Triggers on "get codex to review", "codex review the spec/plan/tech-design/diff", "second opinion from codex", "outside reviewer".
---

# codex-review — Codex as an independent outside reviewer

Runs **Codex** (`gpt-6-astra`, `--sandbox read-only`) as a second-model reviewer of one artifact, then presents its verdict triaged. Read-only: Codex can read the repo but never writes to it.

> **STATUS: SKELETON.** The review prompts under `prompts/**`, the memory system (step 5), and the artifact/file-location logic (step 2) are placeholders pending the owner's input — see the **TODO** markers. Do not treat the current prompt bodies as final.

## Arguments

`<workflow> <stage>`

- **workflow** ∈ { `agora`, `superpowers` }. If omitted, infer from repo layout: a `work/<topic>/` tree present → `agora`; a `docs/superpowers/` tree present → `superpowers`. If ambiguous, ask.
- **stage**:
  - agora: `requirement` | `tech-design` | `implement` | `verify`
  - superpowers: `spec` | `plan` | `implementation`

Examples: `/eureka:codex-review agora tech-design`, `/eureka:codex-review superpowers spec`.

## Flow

1. **Parse** `<workflow> <stage>`. If the combination is unknown, print the valid stages for that workflow and stop.
2. **Locate the artifact(s)** to review. `TODO(file-system):` exact paths/globs are owner-configurable; the defaults below are placeholders:
   | workflow/stage | artifact (default) | supporting context |
   |---|---|---|
   | agora/requirement | `work/<topic>/outputs/requirements_final.md` | — |
   | agora/tech-design | `work/<topic>/outputs/tech_design_final.md` | `requirements_final.md`, `project_dir` |
   | agora/implement | git diff of `project_dir` vs its base ref | the relevant `implementation_plans/*.md` |
   | agora/verify | `work/<topic>/outputs/code_review_final.md` | the diff |
   | superpowers/spec | `docs/superpowers/specs/*-design.md` | — |
   | superpowers/plan | the plan produced by `writing-plans` | the spec |
   | superpowers/implementation | git diff vs the plan/spec | the plan + spec |
3. **Load** `prompts/<workflow>/<stage>.md` — the review rubric + the output format Codex must follow.
4. **Assemble the prompt** = that stage's rubric + the artifact contents + a pointer to the repo root (Codex can read more via its read-only sandbox).
5. `TODO(memory):` pull any prior review memory for this artifact/topic and include it so Codex doesn't re-flag already-resolved or ratified items; write the new verdict back to memory afterward. Placeholder until the owner specifies the memory system.
6. **Run** `scripts/codex-review.sh` with the assembled prompt piped in. It makes the read-only Codex call and prints the review.
7. **Present the verdict triaged**: group findings by severity, and **verify every cited `file:line` against the real repo before trusting it** (Codex can hallucinate locations). Hand the triaged result back into the workflow's fix loop (see `agora-verify-fix-loop` for the agora side).

## Invoking Codex (reference)

`scripts/codex-review.sh` is the **single** place the CLI call lives (mirrors Agora's read-only `codex` preset):

```
{ cat modules/worker/worker.md; printf '\n---\n\n'; cat <prompt>; } \
  | codex exec --skip-git-repo-check --sandbox read-only --model gpt-6-astra -c model_reasoning_effort=high
```

The script puts the worker rules (`modules/worker/worker.md`) before the prompt, as `run-model.sh`
does for every other model call. `EUREKA_WORKER_RULES=0` skips them.

A `--with gemini` second reviewer is a documented **v2** hook — not implemented yet.

## TODO — owner input pending

- **Prompts** — fill `prompts/agora/*.md` and `prompts/superpowers/*.md` with the real rubrics + output formats (kept per-workflow-per-stage so each is independently editable).
- **Memory system** — how prior reviews are stored/recalled per artifact/topic (step 5).
- **File system** — exact artifact locations, and how `<topic>` / base git ref are resolved (step 2).
