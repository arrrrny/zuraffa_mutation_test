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
