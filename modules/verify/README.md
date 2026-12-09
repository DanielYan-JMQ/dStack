# Verify module

Developer-side final branch verification before merge or PR sign-off. Complements product/user QA (`modules/qa`) by checking code diffs, requirement coverage, test strength, and proof-gated findings (`L1–L5`).

## Pieces

| Piece | Kind | Role |
|---|---|---|
| `/eureka:verify-run` | bigger skill | Runs read-only final verification or auto-scoped re-verify, scaling via `--profile fast\|balanced\|strict` |
| `/eureka:implement-fix` | bigger skill | Triages and fixes accepted findings from `verify-report.md` (or `qa-report.md`) with failing-first regression tests, closing the `verify-run -> implement-fix -> verify-run` loop |
| `bin/verify-tool` | script | Deterministic `prep` (incl. React/Vue `frontend_surface` auto-detection), `check` (incl. frontend browser honesty gate), `fix-prep`, and `fix-gate` |
| `bin/ui-probe` | script | Zero-dependency headless Chrome CDP probe (`--url`, `--serve`, `--steps`, `--screenshot`) capturing `console.error`, `pageerror`, failed HTTP 4xx/5xx requests, and reload persistence |
| `modules/verify/verify-template.md` | template | Report contract, `L1–L5` proof rules, and 7-point verification scan (incl. frontend runtime) |
| `tests/test-verify-tool.sh`, `tests/test-ui-probe.sh` | tests | Offline unit tests for `bin/verify-tool` + headless Chrome live probe tests for `bin/ui-probe` |

## Verification loop

`verify-run` (full) -> if `NEEDS REVISION` -> `implement-fix` (triage, minimal fixes, failing-first tests, `fix-gate --commit`) -> `verify-run` (auto scoped `reverify` on `pre_fix_ref..HEAD`) -> `APPROVED`.

## Profiles (`--profile fast|balanced|strict`)

| Profile | Verification depth |
|---|---|
| `fast` | Full diff inspection + native tests + detected frontend `typecheck`/`build` + read-only `L4` probes + `verify-tool check` (no outside reviewers) |
| `balanced` *(default)* | Everything in `fast` + live browser check when frontend files changed (`drive-run` / Playwright / `bin/ui-probe`) + 1 independent `/eureka:review-round` (`lens: code`) |
| `strict` | Everything in `balanced` + 2-reviewer `/eureka:review-round` (`code` + `security`) and dispute cross-check |

## Rules
- **Read-only always:** never edit production or test files. Report verified defects; leave repairs to `implement-run` or `fix`.
- **Proof-gated blockers:** `P1` blocks only at `L3+` (enclosing code traced or command proved). `L1`/`L2` leads go under `## Needs proof` so nothing is dropped and nothing false-blocks.
- **Scoped re-verify:** after fixes, `--since <ref>` verifies closure of named findings and checks only the fix diff for regressions.
