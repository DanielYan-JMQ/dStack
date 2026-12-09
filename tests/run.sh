#!/usr/bin/env bash
#
# Run the agora plugin test suite.
#   ./tests/run.sh                    # everything, including live model calls
#   AGORA_SKIP_LIVE=1 ./tests/run.sh  # offline only (fast, free)
#
# The integration tests make REAL model calls (they skip if the CLI is absent):
#   • codex / antigravity CLI reachability — 1 tiny call each
#   • reviewer prompt contract — 8 reviewer prompts x 2 presets = 16 small calls (a few minutes)
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
rc=0

echo "== plugin structure =="
bash "$HERE/test-plugin-structure.sh" || rc=1

echo "== unit: skill-lint (skill budgets and ratchet) =="
bash "$HERE/test-skill-lint.sh" || rc=1

echo "== unit: eval-tool (blind A/B workspace prep, scrubbing, leak check) =="
bash "$HERE/test-eval-tool.sh" || rc=1

echo "== unit: req-tool (req-run prep and check) =="
bash "$HERE/test-req-tool.sh" || rc=1

echo "== unit: requirement module (intake, route, probes, brief doc-check) =="
bash "$HERE/test-requirement.sh" || rc=1

echo "== unit: design-tool (prep, check, parallel wave planner) =="
bash "$HERE/test-design-tool.sh" || rc=1

echo "== unit: implement-tool (wave planner, gates, commits, coverage) =="
bash "$HERE/test-implement-tool.sh" || rc=1

echo "== unit: verify-tool (verify prep/check, fix-prep/fix-gate, reverify) =="
bash "$HERE/test-verify-tool.sh" || rc=1

echo "== ui: ui-probe (headless Chrome SPA probe; skips without Chrome) =="
bash "$HERE/test-ui-probe.sh" || rc=1

echo "== unit: qa-report (QA room report schema and checks) =="
bash "$HERE/test-qa.sh" || rc=1

echo "== unit: run-model.sh =="
bash "$HERE/test-run-model.sh" || rc=1

echo "== unit: worker rules reach every worker =="
bash "$HERE/test-worker-rules.sh" || rc=1

echo "== unit: build-context =="
bash "$HERE/test-build-context.sh" || rc=1

echo "== unit: resolve-config (task > project > default) =="
bash "$HERE/test-resolve-config.sh" || rc=1

echo "== unit: no default-value drift in prose =="
bash "$HERE/test-no-default-drift.sh" || rc=1

echo "== unit: orchestration contract (dispatch, not inline) =="
bash "$HERE/test-orchestration-contract.sh" || rc=1

echo "== unit: shared prose blocks identical across skills =="
bash "$HERE/test-shared-blocks.sh" || rc=1

echo "== unit: comment-ratio (comment bloat signal) =="
bash "$HERE/test-comment-ratio.sh" || rc=1

echo "== unit: progress (live progress CLI, state rules, hook) =="
bash "$HERE/test-progress.sh" || rc=1

echo "== unit: progress server (API, SSE, path safety) =="
bash "$HERE/test-progress-server.sh" || rc=1

echo "== ui: progress dashboard in headless Chrome (skips without Chrome) =="
bash "$HERE/test-progress-ui.sh" || rc=1

echo "== unit: eureka-deps (per-device package installs) =="
bash "$HERE/test-eureka-deps.sh" || rc=1

echo "== unit: doc-store (doc-compose files) =="
bash "$HERE/test-doc-store.sh" || rc=1
bash "$HERE/test-doc-links.sh" || rc=1

echo "== unit: record (one folder for sessions, evidence, decisions) =="
bash "$HERE/test-record.sh" || rc=1

echo "== unit: eureka-setup (hooks and .env on a device) =="
bash "$HERE/test-eureka-setup.sh" || rc=1

echo "== unit: amend (approved-artifact amendments) =="
bash "$HERE/test-amend.sh" || rc=1

echo "== unit: reviewer-stats (divergence detector) =="
bash "$HERE/test-reviewer-stats.sh" || rc=1

echo "== unit: plan-diff (per-plan review scoping) =="
bash "$HERE/test-plan-diff.sh" || rc=1

echo "== unit: plan-graph (file overlap / concurrency) =="
bash "$HERE/test-plan-graph.sh" || rc=1

echo "== unit: context-audit (mechanical validation of the context library) =="
bash "$HERE/test-context-audit.sh" || rc=1

echo "== unit: brief templates (slot-templated subagent briefs) =="
bash "$HERE/test-brief-templates.sh" || rc=1

echo "== prd suite: brief (slot templates) =="
bash "$HERE/test-brief.sh" || rc=1

echo "== prd suite: ledger (round-over-round findings) =="
bash "$HERE/test-ledger.sh" || rc=1

echo "== review module: review-run (offline, fake reviewers) =="
bash "$HERE/test-review.sh" || rc=1

echo "== prd suite: qledger (question ledger) =="
bash "$HERE/test-qledger.sh" || rc=1

echo "== prd suite: plan-graph steps (cross-repo DAG) =="
bash "$HERE/test-plan-graph-steps.sh" || rc=1

echo "== prd suite: resolve-config (prd keys, stages, dispatch) =="
bash "$HERE/test-resolve-config-prd.sh" || rc=1

echo "== prd suite: prd-trace (traceability gates) =="
bash "$HERE/test-prd-trace.sh" || rc=1

echo "== prd suite: prd-state (step and story progress) =="
bash "$HERE/test-prd-state.sh" || rc=1

echo "== prd suite: publish-sync (Jira / Confluence preview + record) =="
bash "$HERE/test-publish-sync.sh" || rc=1

echo "== prd suite: contract-check (EDD contract vs routes and call sites) =="
bash "$HERE/test-contract-check.sh" || rc=1

echo "== prd suite: fail-closed on malformed input =="
bash "$HERE/test-malformed-input.sh" || rc=1

echo "== prd suite: skills-review fixes (round rules, refuter, decisions, diffs, withdrawn) =="
bash "$HERE/test-skills-review-fixes.sh" || rc=1

echo "== prd suite: skill structure =="
bash "$HERE/test-prd-suite.sh" || rc=1

echo "== prd suite: end-to-end step loop over two git repos =="
bash "$HERE/test-prd-e2e.sh" || rc=1

echo "== unit: prompt contract (offline) =="
bash "$HERE/test-prompt-contract.sh" || rc=1

echo "== unit: review-output checker (offline) =="
bash "$HERE/test-review-checker.sh" || rc=1

echo "== unit: smoke-test assembly (offline) =="
AGORA_DRY_RUN=1 bash "$HERE/test-review-prompts.sh" || rc=1

echo "== integration: codex CLI =="
bash "$HERE/test-codex-cli.sh" || rc=1

echo "== integration: antigravity (agy) =="
bash "$HERE/test-antigravity-cli.sh" || rc=1

echo "== live: reviewer prompt contract (8 prompts x 2 presets = 16 model calls) =="
bash "$HERE/test-review-prompts.sh" || rc=1

echo
if [ "$rc" -eq 0 ]; then echo "ALL TESTS PASSED"; else echo "SOME TESTS FAILED"; fi
exit $rc
