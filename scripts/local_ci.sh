#!/usr/bin/env bash
# The local gate: zci reproduces this repository's pull_request workflows.
# Sources the activation contract and enforces the zuraffa_ci pin before
# running, so a local gate can never silently use a stranger engine.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

. "$ROOT_DIR/scripts/zci_engine.sh"
zci_engine_guard || exit 2
cd "$ROOT_DIR"
exec dart pub global run zuraffa_ci:local_ci --repo "$ROOT_DIR" "$@"
