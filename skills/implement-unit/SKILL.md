---
name: implement-unit
description: Builds one approved implementation unit with vertical-slice TDD, strict file scoping, deslop, and implement-tool gate. Use for a single unit or task. Do not use for multi-wave orchestration or commits.
disable-model-invocation: true
---

# implement-unit

**Level:** small skill.

## Goal
Implement exactly one unit (`unit-NN.md` or `task-N.md`) cleanly, verify it with `bin/implement-tool gate`, and return a compact 4-state receipt.

## Invariants
- Never commit, never run `git add`, never push, and never spawn subagents.
- Never ask the user questions. Return `BLOCKED` or `NEEDS_CONTEXT` in your receipt when a contract mismatch or scope expansion requires an orchestrator or human call.
- Edit only files declared in the unit's `Files:` section. If a prerequisite file or baseline test outside scope is broken, stop and report `BLOCKED`.
- Never claim tests pass without running the exact `Verify` command in this session.

## Workflow
1. **Read inputs.** Read the unit file whole, the relevant `outputs/design.md` interface section, and `modules/implement/worker-playbook.md`. Check nearby repo helpers and patterns before writing new code.
2. **Ensure marker.** If no marker exists yet for this unit in `outputs/build-state.json`, run `bin/implement-tool mark --feature-dir <F> --unit <id> [--repo <path>]`.
3. **Build with vertical-slice TDD.** Follow `modules/implement/worker-playbook.md`. Write one failing behavioral test at a time, then implement minimal code. Run the two-mutation check on critical guards (`strict` mandatory, skip on `fast`).
4. **Deslop before gate.** Re-read your diff. Reuse existing helpers where possible, strip AI-style or narrating comments (keep only brief *why* lines or `shortcut:` notes), and remove speculative guards or stray files.
5. **Mechanical gate.** Run `bin/implement-tool gate --feature-dir <F> --unit <id> [--repo <path>]`. Fix every error (undeclared file, failing `Verify`, comment bloat) until `PASS`. After two failed attempts on the same check, stop and return `BLOCKED` with the tested premise.
6. **Return receipt.** Write brief notes to `history/implement/<unit>/working_notes.md` and output the `<= 15`-line 4-state receipt (`DONE | DONE_WITH_CONCERNS | BLOCKED | NEEDS_CONTEXT`).
