#!/usr/bin/env bash
# The local gate: zci reproduces this repository's pull_request workflows.
# Sources the activation contract and enforces the zuraffa_ci pin before
# running, so a local gate can never silently use a stranger engine.
# gate-timeout: 10800 — the full 5-job gate (analyze + test + 3 platform builds, each re-running tests) exceeds the 5400s fallback at the coverage step
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

. "$ROOT_DIR/scripts/zci_engine.sh"
zci_engine_guard || exit 2
cd "$ROOT_DIR"
# The local engine leaves a job's timeout-minutes unexpanded locally (job
# budget null — zuraffa_ci 1.5.7-1.5.11 workflow_loader reads it raw), so the
# binding local cap is this step ceiling: 3600s, up from the 45m default, and
# it matches GitHub's 60-minute job budget that the ci.yml input provides
# instead. Budgeted jobs (ci__analyze 20m) remain capped by their own budget
# via min(). Default only: an explicit caller --step-timeout still wins.
_step_args=()
case " $* " in
  *" --step-timeout "*) _step_args=() ;;
  *) _step_args=(--step-timeout 3600) ;;
esac
exec dart pub global run zuraffa_ci:local_ci --repo "$ROOT_DIR" "${_step_args[@]}" "$@"
