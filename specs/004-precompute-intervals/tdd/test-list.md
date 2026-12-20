---
feature: 004-precompute-intervals
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 5
planned_at: f9374ad
updated_at: f9374ad
suite_baseline: green
---

# Test List: Precomputed exclusion intervals, line-offset index, single-pass mutant plan

## Outer loop: acceptance behaviors

| id  | behavior                                                                        | traces     | kind    | state   | test |
| --- | ------------------------------------------------------------------------------- | ---------- | ------- | ------- | ---- |
| A1  | Exclusion/whitelist semantics identical to naive matching on a mixed manifest   | US-1, FR-2 | example | DONE | committed (eeefe6e/08f9052) |
| A2  | `count()` parity: plan discovery == naive discovery (all files, all rules)      | US-3, FR-4 | example | DONE | committed (eeefe6e/08f9052) |
| A3  | Dry run on a 5,000+ line file with 20+ regex exclusions completes well under 1s | US-1, FR-1 | example | DONE | committed (eeefe6e/08f9052) |

## Inner loop: unit behaviors

### `lib/src/core/file_mutation_index.dart` (new)

| id  | behavior                                                                        | traces     | kind    | state   | test |
| --- | ------------------------------------------------------------------------------- | ---------- | ------- | ------- | ---- |
| U1  | `LineIndex`: `lineAt(offset)` matches `findLineFromPosition` for every offset   | FR-3       | example | DONE | committed (eeefe6e/08f9052) |
| U2  | `LineIndex.lineStart/lineEnd` match the token helpers at every offset           | FR-3       | example | DONE | committed (eeefe6e/08f9052) |
| U3  | RegexRange intervals: merged sorted `[start,end)`; binary search == allMatches  | FR-1, FR-2 | example | DONE | committed (eeefe6e/08f9052) |
| U4  | LineRange intervals: inclusive lines; binary search == line-scan result         | FR-1, FR-2 | example | DONE | committed (eeefe6e/08f9052) |
| U5  | TokenRange intervals: start-token/end-token edge cases preserved exactly        | FR-2       | example | DONE | committed (eeefe6e/08f9052) |
| U6  | `positionOk(start, end)` checks both sides via binary search (whitelist+excl)   | FR-1       | example | DONE | committed (eeefe6e/08f9052) |
| U7  | Index built once per file: second query does no regex work                      | FR-1       | example | DONE | committed (eeefe6e/08f9052) |

### `lib/src/core/mutation.dart` + `lib/src/mutation_test.dart` (plan)

| id  | behavior                                                                        | traces     | kind    | state   | test |
| --- | ------------------------------------------------------------------------------- | ---------- | ------- | ------- | ---- |
| U8  | `MutantDescriptor` fields: filePath/ruleIndex/matchStart/matchEnd/replIdx/line  | FR-5       | example | DONE | committed (eeefe6e/08f9052) |
| U9  | `plan()` returns per-file ordered descriptors == naive iteration order          | FR-4       | example | DONE | committed (eeefe6e/08f9052) |
| U10 | `_runMutationTest` consumes the plan: zero config parses, zero file reads       | FR-4       | example | DONE | committed (eeefe6e/08f9052) |

## Invariants

- Boundary semantics byte-exact: `start <= pos && pos < end` (regex), inclusive lines (LineRange), token edge cases (TokenRange).
- Plans are immutable once built.

## Out of scope (this cycle)

- Per-test mapping + adaptive ordering (#5 Part B), parallel (#4), sharding (#10), caching (#6), AST (#7).

## Verification commands

- Single test: `dart test {file} -n "{name}"`
- File: `dart test {file}`
- Full suite: `dart test -j 2`
