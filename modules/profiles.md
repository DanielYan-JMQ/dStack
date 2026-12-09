# Global Execution Profiles

Every `eureka-stack` stage skill (`req-run`, `design-run`, `implement-run`, `verify-run`, and `implement-fix`) shares three profiles via `--profile fast|balanced|strict`. Deterministic mechanical gates run in every profile.

| Profile | Intent | `req-run` | `design-run` | `implement-run` | `verify-run` | `implement-fix` |
|---|---|---|---|---|---|---|
| `fast` | Quick, low-cost pass for small tasks or matched evals | Code-grounded brief + decisions + `req-tool check`; skip external review | Grounded design + `design-tool check`; skip external review | Inline when `<= 2` units; mechanical gates + tests + self-deslop; skip external review | Full diff + native tests + read-only `L4` probes + `verify-tool check`; skip outside review | Auto-accept `L3+` `P0`/`P1` + minimal fixes + failing-first tests + `fix-gate --commit` |
| `balanced` *(default)* | Everyday production delivery with bounded review cost | Grounded brief + assumptions-first user dialog + `req-tool check` | Design + `design-tool check` + 1–2 round `review-round` (`lens: design`) | Parallel `[P]` waves + mechanical gates + tests + coverage (`verify-run` owns whole-branch code review) | `fast` + real-browser UI check when frontend changed (`drive-run`/Playwright/`ui-probe`) + 1 round `review-round` (`lens: code`) | 1-screen user triage + isolated fix subagent + failing-first tests + `fix-gate --commit` |
| `strict` | High-risk, multi-surface, or hard-to-reverse work | Grounded brief + `req-tool check` + 1-round `review-round` before user sign-off | Optional `design-it-twice` fork + `design-tool check` + 2-reviewer `review-round` | Mechanical gates + tests + coverage + mutation proof + foundation-wave `review-round` (`lens: code`, never final wave) | `balanced` + 2-reviewer `review-round` (`code` + `security`) + dispute cross-check | `balanced` + 1 round `review-round` (`lens: code`) on fix diff before commit |

## Rules
- **Default is `balanced`** when `--profile` is omitted.
- **Mechanical checks never shrink.** `req-tool check`, `design-tool check`, `implement-tool gate`/`wave-gate`, `verify-tool check`/`fix-gate`, and declared `Verify` commands always run in every profile.
- **Review caps stay bounded.** External review loops never exceed 2 rounds per checkpoint (`fast`: 0, `balanced`/`strict`: 1–2 delta-only rounds).
