---
feature: 003-coverage-test-mapping
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 3
planned_at: f9374ad
updated_at: 77c45b1
suite_baseline: green
---

# Test List: Per-test coverage mapping, adaptive test ordering, FileCoverage off-by-one fix

## Outer loop: acceptance behaviors

| id  | behavior                                                                        | traces     | kind    | state   | test |
| --- | ------------------------------------------------------------------------------- | ---------- | ------- | ------- | ---- |
| A1  | `isUncovered` boundary matrix on the dart lcov fixture (see U1–U4)              | US-1, FR-1 | example | DONE    | test/configuration/parse_coverage_test.dart |
| A2  | Multi-line mutation on a half-covered range is tested (not falsely NotCovered)  | US-1, FR-2 | example | DONE    | test/core/mutation_test.dart |
| A3  | File absent from coverage data → fail closed (runs), same as today              | US-2, FR-4 | example | DONE    | test/configuration/parse_coverage_test.dart |

## Inner loop: unit behaviors

### `lib/src/configuration/coverage.dart`

| id  | behavior                                                                            | traces     | kind    | state   | test |
| --- | ----------------------------------------------------------------------------------- | ---------- | ------- | ------- | ---- |
| U1  | Single line: instrumented covered → false; instrumented uncovered → true            | FR-1       | example | DONE    | test/configuration/parse_coverage_test.dart |
| U2  | Two-line range with no covered line (85,86: 85 is 0-hit, 86 uninstrumented) → true (old code said false) | FR-1       | example | DONE    | test/configuration/parse_coverage_test.dart |
| U3  | Two-line range half-covered (85,87: 0 then 3) → false (old code said true)          | FR-1       | example | DONE    | test/configuration/parse_coverage_test.dart |
| U4  | Range over uninstrumented gap lines only → false (no instrumented lines)            | FR-1       | example | DONE    | test/configuration/parse_coverage_test.dart |
| U5  | start == end degenerate range behaves like single line                              | FR-1       | example | DONE    | test/configuration/parse_coverage_test.dart |
| U11 | Direct `FileCoverage.isUncovered` branch matrix: all 0-hit → true, mixed → false, all covered → false, empty → false, single-line 0-hit → true | FR-1 | example | DONE | test/configuration/parse_coverage_test.dart |
| U6  | Per-test index: `(file, line) -> [TestTarget]` lookup, empty when absent; JSON round trip | FR-3 | example | DONE | test/configuration/per_test_coverage_test.dart |
| U7  | Adaptive ordering: killers first (desc), then duration (asc), then path (deterministic ties) | FR-5 | example | DONE | test/configuration/per_test_coverage_test.dart, test/core/per_test_coverage_wiring_test.dart |
| U8  | Missing per-test data for a line → no per-test targets, the file-level suite runs (fail closed) | FR-4 | example | DONE | test/core/per_test_coverage_wiring_test.dart (W2) |
| U12 | An empty test path is never recorded; `recordKill` adds an unknown killer with kills=1 | FR-3 | boundary | DONE | test/core/per_test_coverage_wiring_test.dart |
| U13 | `TestEventMonitor` resolves the killing test's suite file (`killingTestFile`); null when the events carry no suite | FR-3 | unit | DONE | test/core/per_test_coverage_wiring_test.dart |
| U14 | `TestSelectionEngine.commandForTests` keeps the given order, expands `{tests}` and replaces configured test roots | FR-4 | unit | DONE | test/core/per_test_coverage_wiring_test.dart |
| U15 | `_evaluate` passes the ordered targets of the mutated line to the runner (W1) and none when the line has no data (W2) | FR-4 | wiring | DONE | test/core/per_test_coverage_wiring_test.dart |
| U16 | A recorded kill becomes the first target of the next mutant on that line; lines without a kill keep the file-level suite (W4) | FR-5 | wiring | DONE | test/core/per_test_coverage_wiring_test.dart |
| U17 | `--write-per-test-coverage` writes the updated index with the killing test file and kill counts (W3) | FR-6 | wiring | DONE | test/core/per_test_coverage_wiring_test.dart |

### `lib/src/mutation_test.dart` (wiring)

| id  | behavior                                                                            | traces     | kind    | state   | test |
| --- | ----------------------------------------------------------------------------------- | ---------- | ------- | ------- | ---- |
| U9  | `_runTest` passes the mutation's start and end line (`MutatedLine.lineEnd`) to isCoveredByTests | FR-2       | example | DONE    | test/core/mutation_test.dart |
| U10 | NotCovered reports unchanged for truly uncovered ranges                             | US-1       | example | DONE    | test/core/mutation_test.dart |

## Invariants

- Fail closed: any absence of data ⇒ run the tests (never skip).
- `isUncovered` never returns true for a range with zero instrumented lines.

## Out of scope

- NDJSON streaming, mutant cache/resume (#6), AST engine (#7).
- Consuming an external per-test coverage producer (e.g. `dart test --coverage`
  per suite): the index is loaded from JSON or collected from kills during a
  run; producing the initial per-line map from lcov is a follow-up.

## Cycle 2 (Part B, issue #34)

U6–U8, U12–U17 driven red → green in cycles 4–6 (see cycle-log.md).

## Verification commands

- Single test: `dart test {file} -n "{name}"`
- File: `dart test {file}`
- Full suite: `dart test -j 2`
