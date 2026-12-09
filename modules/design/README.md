# Design module

Turns a clarified requirement into a grounded technical design and small, independent, testable implementation units with computed sequential and parallel execution waves.

## Files

| File | Role |
|---|---|
| `skills/design-run/SKILL.md` | `/eureka:design-run`: grounded tech design, real-options tradeoff check, small testable units, mechanical gate, fast 1–2 round review, and user sign-off |
| `bin/design-tool` | Deterministic CLI (`prep`, `check`, `approve`): locates upstream requirements, checks design sections, unit fields, dead files, line bounds, overlaps, cycles, FR coverage, computes safe parallel waves, and exports SDD tasks on approval |
| `modules/design/design-template.md` | Concise `outputs/design.md` and `outputs/units/unit-NN.md` contract plus one concrete example |
| `modules/design/design-it-twice.md` | Optional parallel 2–3 subagent fork exploration for hard-to-reverse architectural choices |
| `modules/review/lenses/design.md` | Fast-convergence design review lens (delta-only in Round 2+, backed by `modules/review/severity.md`) |
| `tests/test-design-tool.sh` | Offline unit tests for `bin/design-tool`, run by `./tests/run.sh` |

## Quick commands

```bash
# Run tech design on a feature folder
/eureka:design-run docs/agora/<feature> [--profile fast|balanced|strict] [--reviewers codex,fable]

# Run deterministic checks directly
bin/design-tool prep --feature-dir docs/agora/<feature>
bin/design-tool check --feature-dir docs/agora/<feature>
```
