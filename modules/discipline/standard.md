# Skill standard

The standard every new or revised skill in `eureka-stack` follows. Read this file when authoring or reviewing a skill. Do not load it into unrelated sessions.

Context is a finite attention budget, and a frontier model already knows standard engineering practices. Every line in a `SKILL.md` must change a concrete decision and earn its tokens over a raw prompt.

## 1. Decide whether a skill should exist

Pick the lowest-cost, most deterministic layer that solves the problem before writing a skill:

| Layer | Enforced by | Token cost | Use when |
|---|---|---|---|
| 1. Types, lint, tests, structure | Compiler or CI | 0 | Bad states or mistakes can fail mechanically |
| 2. Hook (`hooks/`) | Harness event | 0 | A guardrail or side effect must never be skipped |
| 3. Script (`bin/`) | Shell or Python | Stdout only | Steps are stateful, fragile, or deterministic (fetch, diff, folder setup, exit codes) |
| 4. Repo context (`CLAUDE.md`) | Always loaded | Paid each turn | Non-discoverable gotchas or a tiny compressed routing index (never dump repo summaries) |
| 5. Skill (`skills/<name>/`) | On-demand load | Loaded when active | Reusable procedures, cognitive lenses, taste standards, or workflows |
| 6. Subagent | Isolated context | 4–15× tokens | Noisy exploration, parallel slices, or independent cross-model checks |

**Extract a skill only when it is reusable.** A step used by only one workflow stays inside that workflow or moves into a `bin/` script. Never split one workflow into a chain of single-caller small skills.

**Start from a raw baseline and curate by hand.** Run raw Claude on 2–3 real tasks first, note the exact failures, and write only what fixes them. Never rely on agents to self-generate skills on the fly (SkillsBench found self-generated skills gave no significant gain over baseline).

**Subtract before you add.** When evolving a skill or module, delete dead rules, redundant templates, and speculative guards before adding new lines.

## 2. Pick the skill archetype

Match size and freedom to the job:

| Archetype | Target lines | Freedom | Core content |
|---|---|---|---|
| Cognitive lens | 7–35 | High | 3–5 sharp questions or one invariant |
| Principle or steering leaf | 10–20 | High | Trigger condition and the decision it changes |
| Capability or tool wrapper | 40–140 + `bin/` | Low–medium | Executable scripts, 1 canonical example, error recovery |
| Taste or style standard | 30–80 | Medium | Concrete good-vs-bad examples and pointers to repo files |
| Router or workflow playbook | 60–120 (+ 10–30L playbooks) | Mixed per step | Flat dispatch; scripts own state; agent owns judgment and proof |

## 3. Mechanical budgets (enforced by `bin/skill-lint`)

These limits are `eureka-stack`'s strict local gates (tighter than Anthropic's 500-line ceiling to stop historical bloat):

- **Length:** target **20–80 lines**, warn above **100 lines**, fail above **150 lines**.
- **Frontmatter `description`:** at most **300 characters**, third person, stating what the skill does, when to use it, and when not to use it.
- **Reference depth ≤ 1:** `SKILL.md` may point to a script or one reference file, never a multi-hop chain (`A → B → C`).
- **Composition ≤ 3:** a workflow invokes at most 3 other skills (SkillsBench found focused skills with ≤ 3 modules beat broader bundles).
- **No copy-pasted shared blocks:** new skills must not inline `<!-- shared:* -->` blocks. Put mechanical rules in hooks or scripts, and link short leaf files for judgment rules.
- **No broken local links:** every referenced local `.md` path must exist.

## 4. Activation and invocation discipline

Do not rely on auto-discovery for critical workflows (Vercel's 2026 eval measured 56% non-activation on on-demand skills):

- Set `disable-model-invocation: true` on heavy or explicit slash workflows so they run only when invoked and never misfire.
- If a pointer must fire reliably without a slash command, put one line in a tiny passive index (`CLAUDE.md` or an active router). Do not hope semantic discovery catches it.

## 5. Cost, speed, and accuracy profiles

Every workflow skill names its default profile and includes a fast escape hatch when the input is small:

| Profile | Model and effort | Topology | Default verification |
|---|---|---|---|
| **Fast** | Fast or mid-tier, low–medium | Single agent, 0 subagents, 0 review loops | Lint, typecheck, or targeted unit test |
| **Balanced** *(default)* | Mid or frontier, medium–high | Single lead; optional 1 subagent for noisy reads or diff separation | Run the real command, repro, or test suite |
| **Super-correct** | Frontier high–xhigh for design; mid-tier for execution | Prototype or architect first; 1 adversarial cross-model pass | Keep only run-proven findings; failing-then-passing repro |
| **Governance** | Frontier for contracts; `bin/` scripts for plumbing | Short brief, human sign-off, mechanical `bin/` gates | Mechanical gates, E2E check, explicit human approval (cap prose review at 1 round unless P0 blockers stay open) |

**Economic rules:**
- Collapse serial shell plumbing into one `bin/` script call to cut round-trip latency.
- Keep static prompt prefixes stable so prompt caching hits (up to 90% input discount and 85% latency drop).
- Spend tokens on runtime verification instead of multi-round prose review.

## 6. Writing rules for `SKILL.md`

- **Calibrate freedom per step:** use 3–5 invariants for judgment steps, and a short template plus 1 example for structured outputs. Use 1 literal `bin/` command for stateful or fragile steps.
- **Front-load non-negotiables:** put the 3–5 rules that matter most near the top (models show primacy bias under heavy rule loads).
- **Prefer positive framing and examples:** show one canonical good output instead of a long list of prohibitions.
- **Add a table of contents** at the top of any linked reference file over 100 lines.
- **Delete history and basics:** keep design rationale and past incident stories in `docs/`, not `SKILL.md`. Omit concepts Claude already knows.
- **Name done and stop conditions:** state the observable proof of completion and when to stop and ask the user.
- **Follow the repo writing rules** (short active sentences, common words, no filler, no em-dash connectors).

## 7. Validation before keeping a skill

1. Run `skill-lint <skill>` and fix every failure.
2. Run `/eureka:discipline-review <skill>` for a deletion-first judgment audit.
3. For any non-trivial new skill, run a blinded comparison against raw Claude on 1–2 real tasks (quality, wall-clock time, and token cost). Inspect the raw transcript to confirm the skill fired and was read. Delete or trim any skill that fails to beat the baseline.
