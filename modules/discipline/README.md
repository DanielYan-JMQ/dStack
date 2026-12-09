# Discipline module

Keeps `eureka-stack` skills lean, reusable, fast, and proven against raw Claude.

## Files

| File | Role |
|---|---|
| `modules/discipline/standard.md` | Single source of truth for skill creation and review: primitive ladder, reuse gate, 5 archetypes, budgets, and cost/speed/accuracy profiles |
| `modules/discipline/eval-guide.md` | Trigger evals, blinded 2-arm A/B protocol, 4+2 `/30` rubric, held-out & swap checks, field lessons, and skill/code performance testing |
| `modules/discipline/examples.md` | Concrete before-and-after patterns for trimming bloat, moving plumbing to scripts, and tightening descriptions |
| `modules/discipline/sources.md` | Primary papers, vendor docs, and explicit notes on which numeric limits are local calibrations |
| `skills/discipline-guide/SKILL.md` | `/eureka:discipline-guide`: loads the skill creation standard and standing rules into the current session |
| `skills/discipline-review/SKILL.md` | `/eureka:discipline-review`: audits a named skill or the skill active in this session, proposes cuts or moves to scripts/hooks, and delegates `--eval` to `discipline-eval` |
| `skills/discipline-eval/SKILL.md` | `/eureka:discipline-eval`: runs one blinded 2-arm A/B eval via `bin/eval-tool`, returning `/30` scores, speed/token telemetry, downstream proof, and defect autopsy |
| `bin/skill-lint` | Mechanical linter for line budget, description length, hop depth, broken refs, shared blocks, and composed-skill count |
| `bin/eval-tool` | Deterministic neutral workspace prep, timed/logged parallel runs (`AGORA_CALL_LOG`), blinding/leak check, unblinding, and verdict report |
| `tests/skill-lint-baseline.json` | Ratchet ceilings for existing oversized skills so they can only shrink |
| `tests/test-skill-lint.sh` | Unit and repo ratchet tests, run by `./tests/run.sh` |
| `tests/test-eval-tool.sh` | Unit tests for `bin/eval-tool`, run by `./tests/run.sh` |

## Quick commands

```bash
# Load the skill creation rules for this session
/eureka:discipline-guide

# Audit the current session's skill or a named skill
/eureka:discipline-review
/eureka:discipline-review <skill>
/eureka:discipline-review <skill> --eval "<real task>"

# Run a standalone blinded A/B eval against a raw agent
/eureka:discipline-eval <skill> "<real task>"

# Run the mechanical linter directly
bin/skill-lint <skill>
bin/skill-lint --all --baseline tests/skill-lint-baseline.json

# Tighten the baseline after shrinking an existing skill
bin/skill-lint --write-baseline tests/skill-lint-baseline.json
```
