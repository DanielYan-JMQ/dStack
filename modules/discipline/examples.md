# Skill patterns: before and after

Concrete examples showing how to apply the skill standard without losing reliability.

## 1. Replace shell choreography with one `bin/` command

**Before (multi-step shell logic written as markdown prose):**
```markdown
1. Check `git rev-list --left-right --count origin/$BASE...HEAD`. If behind >= 30, stop.
2. Create `docs/agora/<slug>/inputs/` and write `agora.json` with `suite: pending`.
3. Run `fetch-jira <KEY>`, retry once on exit 4, redact with `doc-store redact`.
4. Run `git log --grep=<KEY>` and `gh pr list --search <KEY>` to check prior work.
```

**After (one low-freedom script call):**
```markdown
1. Run `bin/req-prep <input> --json`.
2. Stop if `status` is `stale_branch` or `already_built`, and show the printed facts to the user.
```

## 2. Replace negative lists with positive framing and 1 example

**Before (negative prohibitions):**
```markdown
- Never write vague questions.
- Do not ask more than 4 questions or ask things the code can answer.
- Avoid open-ended prompts with no recommendation.
- Never hide what changes under each option.
```

**After (positive rule plus one concrete example):**
```markdown
Ask at most 4 blocking product questions that the code cannot answer. Put the recommended option first with what each choice changes:

Q-1: Should archived users stay visible in export CSVs?
- Exclude archived users (Recommended): matches UI list; avoids leaking inactive emails.
- Include with `archived_at` column: keeps audit trail; adds one column to downstream parser.
```

## 3. Tighten frontmatter descriptions

**Before (over-broad workflow summary, no negative boundary):**
```yaml
description: Use this comprehensive workflow skill whenever you need to take a raw ticket or prose input and walk through staging, classification, sizing, scaffolding, parallel analysis, code mapping, question sorting, routing, and brief checks before starting specs or PRDs.
```

**After (crisp, third-person, explicit negative boundary, manual opt-in):**
```yaml
description: Turns one raw ticket or prose request into a short brief, blocking questions, and a workflow route. Use when starting a new ticket. Do not use for read-only code questions.
disable-model-invocation: true
```

## 4. Add a fast escape hatch to Balanced skills

```markdown
## Fast exit
If reading 1–2 files answers the task completely with no product ambiguity, skip scaffolding and reply directly in under 15 lines.
```
