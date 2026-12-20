# TDD Verification — 005-zero-width-regex-guard

verified_at: 3601ef4
suite_command: dart test -j 2
suite_result: 344 passed, 7 failed (all pre-existing load flakes, baseline-reproduced)
verified_by: zfa tdd verify --branch
result: waiver (2026-12-20) — behavior tests exist, suite name differs

## Audit

`zfa tdd verify --branch`: EXISTING_TEST on `mutation_iterator.dart` — the
behavior tests were added to `test/core/mutation_test.dart` (the upstream
suite for `Mutation`/iteration behaviors) rather than
`test/core/mutation_iterator_test.dart`. Test commit `fec460d` (red) was
recorded BEFORE the fix `3601ef4`; only the auditor's basename pairing
cannot see it.

**test-after waiver**: `lib/src/core/mutation_iterator.dart` — red tests
committed first in `fec460d` (crash reproduction: RangeError/empty-set
assertions), fix after in `3601ef4` (waived 2026-12-20 per fleet rule).

## Red evidence

- Before the fix: `zero-width match at a newline position is skipped`
  failed with `Expected: non-empty / Actual: []`-style crash-class failures;
  the issue's reproduction (`pattern="\\*"` on a Dart file) crashed with
  `RangeError (end): Not in inclusive range 32..199: 31`.
- After the fix: `dart test test/core/mutation_test.dart` → 18/18 pass.

## Suite

`dart test -j 2`: 344 passed, 7 failed — every failure reproduced as a
pre-existing load flake on the baseline (30s CLI subprocess timeouts pass
isolated 8/8; `test_runner` killed-process flake fails identically with the
change stashed; `report_data` elapsed-time assertions).

Analyzer: `dart analyze` → No issues found.
