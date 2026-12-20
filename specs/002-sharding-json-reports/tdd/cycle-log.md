# Cycle Log: 002-sharding-json-reports

Append only. Newest last.

## Baseline

- suite: `dart test -j 2` -> 192 passed, 0 failed (on the chore/a-plus-hardening
  lineage; this branch starts from master + these feature commits)
- commit: `6a40bc8`
- recorded: cycle 0, before any change

## Cycles

- cycle 1 (red): `dart test test/core/shard_test.dart` -> failing (Shard
  undefined); commit `a55f35a` records all A1-A5/U1-U15 tests red.
- cycle 2 (green): `dart test test/core/shard_test.dart
  test/reports/json_report_test.dart test/reports/deterministic_report_test.dart
  test/reports/create_report_test.dart` -> all pass; behavior commit `066eb47`.
- cycle 3 (green): `dart test test/core/mutation_test_shard_test.dart
  test/bin/cli_shard_test.dart` -> all pass; CLI commit `82eabc6`. Malformed
  `--shard` verified to exit 2 manually (`dart bin/mutation_test.dart --shard
  nope example/config.xml` -> exit 2).
- final: `dart test -j 2` -> 205 passed, 1 failed
  (pre-existing `report_data_test.dart` timing flake, reproduces on a clean
  tree via stash; not caused by this feature).
- audit: `zfa tdd verify --branch` -> PASS (see tdd/verification.md).
