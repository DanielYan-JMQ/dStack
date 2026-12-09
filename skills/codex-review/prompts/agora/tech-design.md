# Codex review prompt — Agora · Tech Design

> **SKELETON — placeholder.** The owner will supply the final rubric and output
> format. Do not treat the bullets below as authoritative yet.

You are an **independent outside reviewer** (a different model from the author).
Review the artifact described below on its own merits and report problems plainly.

- **Artifact under review:** `work/<topic>/outputs/tech_design_final.md` (+ `requirements_final.md`, the project codebase)
- **Read-only:** you may read anything else in the repo for context, but do not propose
  edits as if you were the implementer — you are a reviewer.

## What to check (TODO — replace with the real rubric)
- TODO: codebase grounding (every referenced class/table/service actually exists)
- TODO: technical feasibility; requirements coverage; completeness

## Output format (TODO — replace with the real format)
- Findings grouped by severity (e.g. P0 / P1 / P2), each with:
  - a precise `file:line` (or artifact section) location,
  - what is wrong and why it matters,
  - a concrete suggested fix.
- End with a one-line overall verdict.

---
<!-- The codex-review skill appends the artifact contents and a repo pointer below this line. -->
