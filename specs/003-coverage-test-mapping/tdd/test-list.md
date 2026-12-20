---
feature: 003-coverage-test-mapping
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 3
planned_at: f9374ad
updated_at: f9374ad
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
| U6  | Per-test index: `(file, line) -> [TestTarget]` lookup, empty when absent            | FR-3       | example | PENDING (next cycle) | — |
| U7  | Adaptive ordering: killers first (desc), then duration (asc)                        | FR-5       | example | DONE    | committed (8055470/4ef772a) |
| U8  | Missing per-test data for a file → fall back to file-level suite (fail closed)      | FR-4       | example | PENDING (next cycle) | — |

### `lib/src/mutation_test.dart` (wiring)

| id  | behavior                                                                            | traces     | kind    | state   | test |
| --- | ----------------------------------------------------------------------------------- | ---------- | ------- | ------- | ---- |
| U9  | `_runTest` passes the mutation's start and end line (`MutatedLine.lineEnd`) to isCoveredByTests | FR-2       | example | DONE    | test/core/mutation_test.dart |
| U10 | NotCovered reports unchanged for truly uncovered ranges                             | US-1       | example | DONE    | test/core/mutation_test.dart |

## Invariants

- Fail closed: any absence of data ⇒ run the tests (never skip).
- `isUncovered` never returns true for a range with zero instrumented lines.

## Out of scope (this cycle — spec'd, wired next)

- NDJSON streaming, mutant cache/resume (#6), AST engine (#7).
- US-2 per-test index (U6/U8) and US-3 adaptive ordering (U7).

## Verification commands

- Single test: `dart test {file} -n "{name}"`
- File: `dart test {file}`
- Full suite: `dart test -j 2`
