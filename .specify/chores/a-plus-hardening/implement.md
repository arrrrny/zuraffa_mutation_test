# Chore Implementation: a-plus-hardening

- **Slug**: a-plus-hardening
- **Implemented**: 2026-12-19/20
- **Assessment**: ./assessment.md
- **Status**: applied
- **Branch**: `chore/a-plus-hardening`

## Summary

All three A+ hardening layers from issue #12 are applied: strict analyzer
configuration (repo-wide zero issues), a clean CLI exit-code contract with
typed handlers and stderr diagnostics pinned by process tests, and
unmodifiable collections on the core value models.

## Changes

| File | Change | Notes |
|------|--------|-------|
| `analysis_options.yaml` | modified | strict-casts/strict-inference/strict-raw-types; `unused_import`/`dead_code` as errors; `unawaited_futures`, `discarded_futures`, `cancel_subscriptions`, `close_sinks`, `prefer_final_locals`; `example/**` excluded as deliberate mutation-target fixture |
| `bin/mutation_test.dart` | modified | exit contract 0/1/2 (`exit(-1)`→255 gone); `ArgParser`-typed handlers; usage/processing diagnostics to stderr; argResults fields cast at the boundary |
| `test/bin/cli_exit_codes_test.dart` | added | 6 process tests pinning 0/1/2 + stderr contract, incl. an end-to-end gate-failure run in a temp fixture project |
| `lib/src/core/commands.dart` | modified | `Command.arguments` is an unmodifiable copy |
| `lib/src/configuration/configuration.dart` | modified | `TargetFile.path` final; `TargetFile.whitelist` unmodifiable copy |
| 30 files (lib+test) | modified | mechanical `var`→`final` locals from `dart fix --apply` |
| `README.md` | modified | exit-code table + stderr/stdout contract documented |

## Local Verification

- `dart analyze` → **No issues found!** (strict mode repo-wide)
- `dart format --set-exit-if-changed lib bin test` → clean
- `dart test` full suite → green except the 2 pre-existing
  `report_data_test.dart` timing flakes (red at baseline before this work)
- `dart test test/bin/cli_exit_codes_test.dart` → 6 passed

## Deviations from Assessment

- `zfa tdd verify --branch` FAILs by design on this chore: the audit counts
  every lib-file diff as behavior, and the mechanical lint sweep touches 15
  lib files with zero behavior change. Per the fleet TDD gate, the PR body
  carries the explicit `test-after` waiver line for that sweep, while the
  genuinely behavioral commits (CLI contract) are pinned by the 6 new
  process tests.
- The exit-code 1 test runs the CLI against a minimal temp fixture project
  instead of the repo's example config (the 98-mutant example sweep takes
  ~35 min under pool-host load and mutates example sources mid-run — the
  leftover-mutated-file hazard PR #13's finally-restore already fixes).

## Follow-ups

- None required.
