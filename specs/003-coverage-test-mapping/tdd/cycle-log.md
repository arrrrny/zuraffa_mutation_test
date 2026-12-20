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
- cycle 4 (red, Part B / issue #34): the Part B work that never landed with
  PR #22 was recovered: index red tests cherry-picked (b3fb677) and new red
  tests for the corrected wiring committed (f853135) ->
  `dart test test/core/per_test_coverage_wiring_test.dart
  test/configuration/per_test_coverage_test.dart` -> red for the right
  reason: `Method not found: 'PerTestCoverageIndex'`, `The getter
  'killingTestFile' isn't defined`, `The method 'commandForTests' isn't
  defined`, `No named parameter with the name 'perTestCoverage'`.
- cycle 5 (green): `PerTestCoverageIndex` (kills desc, duration asc, path
  tie-break, empty paths ignored, `linesOf`), `TestEventMonitor` /
  `TestReport.killingTestFile` (the runner's `killingTest` is a test NAME,
  the suite path is the file), `TestRunner.run(testTargets:)` through the new
  order-preserving `TestSelectionEngine.commandForTests` (`{tests}` expanded,
  configured roots replaced, never sorted), `MutationData.perTestCoverage`,
  `MutationTest(perTestCoverage:, writePerTestCoverage:)` recording kills per
  mutant as project-root-relative test paths and writing the index back, CLI
  flags `--per-test-coverage` / `--write-per-test-coverage` ->
  56/58 pass; the two failures were test-side: the engine fixture had no
  `test/domain` directory (so the root was not recognised) and W2 assumed no
  kill would be recorded (the adaptive in-run kill IS the feature).
- cycle 6 (green): fixture fixed, W2 rewritten with a non-killing runner, W4
  added (null, null, [killer], ... adaptive sequence; list matcher fixed to
  `anyElement(equals(...))`) -> `dart test test/core/per_test_coverage_wiring_test.dart
  test/configuration/per_test_coverage_test.dart test/core/test_events_test.dart
  test/core/test_selection_test.dart test/core/incremental_run_test.dart
  test/core/parallel_test.dart test/mutation_test_test.dart` -> 58/58 pass,
  `dart analyze` -> No issues found.
