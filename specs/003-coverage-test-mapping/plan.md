# Plan: Per-test coverage mapping, adaptive test ordering, FileCoverage off-by-one fix

**Feature ID**: 003-coverage-test-mapping
**Issue**: arrrrny/zuraffa_mutation_test#5

## Design

### Part A (this cycle): the verified bug fix

- `FileCoverage.isUncovered(start, end)` rewritten to count instrumented and
  uncovered lines over the inclusive range `[start, end]`:
  - returns true only when ≥1 line is instrumented and every instrumented
    line has 0 hits (all-uncovered),
  - returns false when no line in the range is instrumented (fail closed,
    unchanged single-line semantics),
  - fixes the off-by-one: old code compared `end - start` against an
    `end - start + 1` line count.
- `ProjectLineCoverage.isCoveredByTests(file, lineStart, [lineEnd = -1])`
  normalizes `lineEnd < lineStart` (including the `-1` default) to
  `end = lineStart`, so single-line calls behave exactly like a 1-line range
  and multi-line mutations pass their end line.
- Dead `_containsUncoveredLine` removed (subsumed by the new loop).
- Boundary matrix (fixture `dart_coverage_lcov.info`, lines 81–95):
  `(84, 84) → true`, `(85, 85) → false`, `(85, 86) → false`,
  `(85, 87) → true`, `(88, 94) → true` — all pinned in
  `test/configuration/parse_coverage_test.dart`.

### Part B (next cycle, spec'd in tdd/test-list.md U6–U8)

- Per-test coverage index: `(file, line) -> List<TestTarget>`, loadable from
  an artifact or collectable during a baseline pass.
- Adaptive fastest-killer-first ordering: targets ordered by kill history
  (desc) then baseline duration (asc).
- Missing per-test data fails closed to the file-level suite.
