#!/usr/bin/env bash
# The local gate: zci reproduces this repository's pull_request workflows.
# Sources the activation contract and enforces the zuraffa_ci pin before
# running, so a local gate can never silently use a stranger engine.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

. "$ROOT_DIR/scripts/zci_engine.sh"
zci_engine_guard || exit 2
cd "$ROOT_DIR"
# The local engine reads a job's timeout-minutes literally and does not expand
# the reusable workflow's test-timeout input into the job budget (zuraffa_ci
# workflow_loader reads it raw, 1.5.7-1.5.11), so without this the ci__test
# job stays capped at the pinned workflow's 20 (1200s) locally. GitHub gets
# the 60-minute budget from the ci.yml input instead. Budgeted jobs
# (ci__analyze 20m) remain capped by their own budget via min(). Default only:
# an explicit caller --step-timeout still wins.
_step_args=()
case " $* " in
  *" --step-timeout "*) _step_args=() ;;
  *) _step_args=(--step-timeout 3600) ;;
esac
exec dart pub global run zuraffa_ci:local_ci --repo "$ROOT_DIR" "${_step_args[@]}" "$@"
