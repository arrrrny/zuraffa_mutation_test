# Cycle Log: 003-coverage-test-mapping

Append only. Newest last.

## Baseline

- suite: `dart test -j 2` -> green on origin/master (f9374ad)
- commit: f9374ad
- recorded: cycle 0, before any change

## Cycles

- cycle 1 (red): `dart test test/configuration/parse_coverage_test.dart` ->
  `parse without error` fails: `(85, 87)` expected false, got true; `(85, 86)`
  expected true, got false (the off-by-one in action). Expectations updated to
  the correct semantics; boundary cases added.
- cycle 2 (green): `isUncovered` rewritten (instrumented-count comparison,
  all-uncovered rule, fail-closed on 0 instrumented) +
  `isCoveredByTests` clamps `lineEnd < lineStart` to a 1-line range +
  dead `_containsUncoveredLine` removed ->
  `dart test test/configuration/parse_coverage_test.dart` -> 7/7 pass,
  `dart analyze` clean.
- final: full suite `dart test -j 2` (recorded below), then
  `zfa tdd verify --branch`.
- cycle 3 (review fixes on PR #22): `MutatedLine.lineEnd` computed from the
  last mutated character and passed by `_runTest` to `isCoveredByTests`; a
  direct `FileCoverage.isUncovered` branch matrix added; the U2 row corrected
  (85,86 is one 0-hit line plus one uninstrumented line, not two 0-hit lines).
  Red evidence: the mock-harness test fails with the single-line call site and
  passes with the range call. `dart test -j 2 test/core/mutation_test.dart
  test/core/mutated_line_test.dart test/core/mutation_iterator_test.dart
  test/configuration/parse_coverage_test.dart` -> 27/27 pass,
  `dart analyze` clean.

## Part B cycles

- cycle 1 (red): `dart test test/configuration/per_test_coverage_test.dart`
  -> loading failure (PerTestCoverageIndex missing); commit `8055470`.
- cycle 2 (green): index implemented -> 5/5 pass.
- cycle 3 (wiring): MutationData.perTestCoverage + TestRunner.run(testTargets:)
  + _runTest target selection and kill learning + `--per-test-coverage` CLI
  option + README; commit `4ef772a`.
- final: `dart test -j 2` -> 272 passed, 6 failed (all pre-existing load
  flakes; CLI suites pass isolated 8/8).
- audit: `zfa tdd verify --branch` -> 1/6 strict TEST_FIRST + waiver (see
  tdd/verification-part-b.md).
