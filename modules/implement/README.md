# Implement module

Turns an approved design (`outputs/design-approved.json` or `outputs/units/unit-NN.md`) into tested, reviewed code wave by wave while keeping the main chat session clean.

## Files

| File | Role |
|---|---|
| `skills/implement-run/SKILL.md` | `/eureka:implement-run` (Level: bigger): runs in one orchestrator subagent, executes waves via CLI workers, gates each unit and wave, closes coverage gaps, and composes `implement-unit`, `implement-coverage`, and `review-round` |
| `skills/implement-unit/SKILL.md` | `/eureka:implement-unit` (Level: small): atomic single-unit builder using vertical-slice TDD, reuse ladder, pre-handoff deslop, and `bin/implement-tool gate` |
| `skills/implement-coverage/SKILL.md` | `/eureka:implement-coverage` (Level: small): bounded 3-round test-only loop closing uncovered lines from the project's configured `coverage_cmd` |
| `bin/implement-tool` | Deterministic CLI (`prep`, `mark`, `gate`, `wave-gate`, `coverage`, `commit-wave`, `ruling`, `status`): validates DAG waves, tracks resumable `build-state.json`, checks actual-diff scope and coverage pragmas, and runs path-scoped wave commits |
| `modules/implement/worker-playbook.md` | Concise worker execution contract (vertical-slice TDD, two-mutation test rule, Deviation Rules 1–4, deslop pass, and 4-state receipt) |
| `modules/review/lenses/code.md` | Fast-convergence code review lens (`lens: code`, delta-only in Round 2+) for `/eureka:review-round` |
| `modules/profiles.md` | Shared `fast \| balanced \| strict` profile definitions used by `design-run` and `implement-run` |
| `tests/test-implement-tool.sh` | Offline test suite for `bin/implement-tool` |

## Quick commands

```bash
# Run full wave implementation
/eureka:implement-run docs/agora/<feature> [--profile fast|balanced|strict] [--commit off|ask|wave] [--serial]

# Build one unit directly
/eureka:implement-unit docs/agora/<feature> unit-01

# Inspect resumable state
bin/implement-tool status --feature-dir docs/agora/<feature>
```
