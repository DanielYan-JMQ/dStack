---
name: discipline-guide
description: Loads modules/discipline/standard.md into the current session so every skill created or edited stays lean, reusable, and faster than a bloated workflow. Use when authoring or editing skills in this chat. Do not use to audit a finished skill.
disable-model-invocation: true
---

# discipline-guide

**Level:** small skill.
**Profile:** Fast (session lens; reads the standard once and applies it to every skill change in this chat).

## First action
Read `modules/discipline/standard.md` in full before drafting or editing any skill. Read `modules/discipline/examples.md` when you need concrete before-and-after patterns.

## Standing actions for this session
1. **Challenge the layer first.** Before writing a skill, check the primitive ladder and reuse gate in `modules/discipline/standard.md`. If a lint, hook, `bin/` script, or inline step fits better, propose that instead.
2. **Start from raw-prompt failures.** Name the 1–3 concrete mistakes a raw prompt makes on the task, and write only what fixes them.
3. **Follow every budget and profile rule** in `modules/discipline/standard.md` and `modules/document/standards/writing-rules.md`.
4. **Verify before reporting done.** Run `skill-lint <name>`, `doc-store check --file skills/<name>/SKILL.md`, and `./tests/test-plugin-structure.sh`. Never commit or push.

## Reply
If the user included a task, apply the rules and proceed. Otherwise confirm in two lines that the discipline standard is active and wait for the task.
