# Feature: Per-test coverage mapping, adaptive test ordering, FileCoverage off-by-one fix

**Feature ID**: 003-coverage-test-mapping
**Issue**: arrrrny/zuraffa_mutation_test#5
**Priority**: P1

## Summary

Three related coverage/test-selection improvements, one verified bug fix:

1. **Off-by-one bug (verified)**: `FileCoverage.isUncovered(start, end)` counts the inclusive range `start..end` (`end - start + 1` lines) but compares the count against `end - start`, so a multi-line range is reported *uncovered* when even one line is covered (false detection) and *covered* when all lines are uncovered (false skip). Multi-line mutations never pass `lineEnd` at the only call site (`_runTest` in `lib/src/mutation_test.dart`).
2. **Per-test coverage mapping**: `ProjectLineCoverage` answers only "was line L hit by any test". A per-test index `(sourceFile, line) -> List<TestTarget>` lets each mutant run only the test files that actually execute the mutated line.
3. **Adaptive fastest-killer-first ordering**: candidate test targets per mutant are ordered by past kill history on the same file/region, then by ascending baseline duration, so with fail-fast (#1) the most likely killer runs first.

## User Stories

- **US-1 (bug fix)**: As a user providing multi-line mutation ranges with lcov coverage, I want `isUncovered` to classify a range correctly — uncovered only when every instrumented line in `[start, end]` has 0 hits and at least one line is instrumented — so that partially covered ranges are not falsely skipped.
  - FR-1: `isUncovered(start, end)` returns true only when all instrumented lines in the inclusive range have 0 hits and at least one line is instrumented; a fully covered or non-instrumented range returns false.
  - FR-2: multi-line mutations pass both start and end line to `coverageData.isCoveredByTests` at the `_runTest` call site.
- **US-2 (per-test mapping)**: As a user with per-test coverage data, I want mutants to run only the test files covering the mutated line.
  - FR-3: a loadable per-test index maps `(file, line)` to test targets (artifact file or collectable during a baseline pass).
  - FR-4: mutants on lines with per-test hits execute only those targets; missing data fails closed to the file-level/full-suite path (never falsely skips).
- **US-3 (adaptive ordering)**: As a user with kill-history data, I want the most likely killer tests to run first.
  - FR-5: targets ordered by (kill history on file/region desc, baseline duration asc).
  - FR-6: ordering data persists across runs when a cache artifact is provided.

## Out of scope

- Mutant cache/resume (issue #6's scope).
- AST-aware engine (issue #7's scope).

## Acceptance criteria

See `tdd/test-list.md` (A1–A3 acceptance behaviors, U1–U12 unit behaviors).
