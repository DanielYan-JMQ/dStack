# Evidence and sources

Primary studies and vendor documentation behind the `discipline` module. Keep this file separate from `SKILL.md` so citations stay auditable without spending runtime tokens.

## 1. Published studies and vendor docs

| Rule or concept | Source | Key finding |
|---|---|---|
| Focused skills (≤ 3 modules); avoid ad-hoc self-generated skills | **SkillsBench**, Xiangyi Li et al. (77 authors, advised by Dawn Song), `arXiv:2602.12670` | Across 87 tasks and 18 setups, curated skills lifted pass rates from 33.9% to 50.5%. Focused skills with ≤ 3 modules beat broader bundles. Self-generated skills gave no significant gain on average. |
| Minimal repo context; cut discoverable prose | **ETH Zurich**, Gloaguen et al., *"Evaluating AGENTS.md"*, `arXiv:2602.11988` | LLM-generated context files added +2.45 steps (+20% cost, ~-0.5% pass) on SWE-bench Lite and +3.92 steps (+23% cost, ~-2% pass) on CTXbench via over-exploration. Recommend minimal non-discoverable facts only. |
| Auto-trigger non-activation; manual opt-in or tiny passive index | **Vercel Engineering**, *"AGENTS.md outperforms skills in our agent evals"* (Jan 27, 2026) | On Next.js 16 evals, agents failed to invoke on-demand skills 56% of the time (53% pass, equal to no docs). Explicit prompting reached 79%. A compressed ~8KB passive index hit 100%. |
| Low constraint count; front-load non-negotiables | **ManyIFEval**, Harada et al. (OpenReview, 2025) & **IFScale**, Jaroslawicz et al., `arXiv:2507.11538` (July 2025) | Joint compliance over $n$ orthogonal rules decays as $p^n$. Under 10–500 constraints, top 2025 models fell to ~68% at 500 rules and showed strong primacy bias toward earlier rules. |
| Context rot and finite attention budget | **Chroma Research**, *"Context Rot: How Increasing Input Tokens Impacts LLM Performance"* (July 2025) & **Anthropic**, *"Effective context engineering for AI agents"* | Recall and instruction-following degrade well before nominal context limits. Anthropic recommends compaction, tool-output filtering, external state, and isolated subagents. |
| Progressive disclosure, 1-hop refs, Degrees of Freedom, scripts (stdout only), TOC, baseline-first evals | **Anthropic**, *Skill authoring best practices* & *Agent Skills spec* (`agentskills.io`) | Specifies ~100-token metadata, body under 500 lines, 1-level-deep links, matching freedom to task fragility, running scripts externally, TOCs on long reference docs, and patching only observed baseline failures. |
| Multi-agent token multiplier | **Anthropic Engineering**, *"How we built our multi-agent research system"* | Single agents average ~4× chat tokens; multi-agent systems average ~15× chat tokens, requiring high-value or parallelizable tasks to justify cost. |
| Stable prefix ordering | **Anthropic**, *Prompt caching documentation* | Stable prefix reads deliver up to 90% input cost savings and up to 85% TTFT latency reduction. |
| Deterministic hooks vs. prose; blinded order-swapped evals | **Claude Code / Antigravity docs**, `pstack` (`eval.md`, `no-prose`, `correct`), and `eureka-stack` ATS checkbox incident (`fix/SKILL.md`) | Mandatory guardrails belong in hooks or code (0 tokens, cannot hallucinate). Swapped A/B judging cancels order bias; raw transcript checks confirm real activation. |
| Design probes, base-and-graft forks, separate-before-serializing, blast-radius proofs, subtract-first | **`pstack`** (`04-design.md`, `architect`, `arena`, `blast-radius`, `prototype`, `multi-phase-plan`, `principle-*`) | Settle empirical unknowns with throwaway probes; prove the single safety fact beyond grep; separate state before serializing; pick a base and graft losing strengths; subtract dead paths before adding; pair unit tests with live or perf proof when warranted. |
| Reuse ladder, minimal diffs, why-only comments, injected-bug evals | **`DietrichGebert/ponytail`** (585-session Opus benchmark, `2026-10-07-agentic.md`) | Reuse-first ladder and anti-bloat rules cut delivered LOC by 53%, output tokens by 45%, wall time by 41%, and cost by 26%, while raising injected-bug catch rate from 46% to 66% at equal or higher security pass rates. |
| Assumptions-first tables, settlement provenance, ambiguity taxonomy, delta specs | **`EveryInc/ce-brainstorm`**, **`github/spec-kit`**, **`Fission-AI/OpenSpec`**, **`gsd-build/get-shit-done`** (`discuss-phase`) | Batch assumptions with confidence and "if wrong" stakes cut user turns; recording rejected alternatives prevents downstream re-litigation; silent ambiguity scans catch brownfield risks without checklist theater; behavior-delta framing keeps internals out of requirements. |

## 2. Local `eureka-stack` calibrations (not paper constants)

- **`MAX_LINES = 150` (warn > 100, target 20–80):** Anthropic's ceiling is 500 lines. We set 150 to counter `eureka-stack`'s 400–560 line bloat and match `pstack`'s 60-skill corpus (median 20, max 165). Adjustable in `bin/skill-lint`.
- **`MAX_DESC_CHARS = 300`:** Tighter than Anthropic's ~100-token (~350–400 char) rule of thumb because `eureka-stack` carries 50+ skills in its catalog.
- **Reuse gate (extract only when reusable):** Matches `docs/requirement-module-design.md` Rule R4 and SkillsBench's ≤ 3 modules result.
- **Profile names (`Fast`, `Balanced`, `Super-correct`, `Governance`):** Local labels mapping Anthropic's 1×/4×/15× economics onto `eureka-stack` workflows.
