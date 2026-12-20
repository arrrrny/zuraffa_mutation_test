---
feature: process-tree-reliability
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 7
planned_at: 1408e0a
updated_at: 1408e0a
suite_baseline: red
---

# Test List: Process-tree leaks, crash-safe restoration, SIGTERM, O(N²) output, XML command parsing

Baseline note: suite baseline is red only due to two pre-existing timing flakes
(`test/reports/report_data_test.dart` `Elapsed: 0:00:00` assertions under host
load). They predate this bug and are out of scope (see spec.md).

## Outer loop: acceptance behaviors

| id  | behavior                                                                     | traces | kind   | state | test |
| --- | ---------------------------------------------------------------------------- | ------ | ------ | ----- | ---- |
| A1  | Timeout aborts the whole descendant tree, escalating to SIGKILL on survivors | AC-1   | example | DONE | `test/core/test_runner_test.dart::U10`, `test/core/system_interactions_test.dart::U12` |
| A2  | A throwing mutation run leaves the original file restored on disk           | AC-2   | example | DONE | `test/mutation_test_test.dart::U13` |
| A3  | SIGTERM (POSIX) aborts the sweep and restores files before exit             | AC-3   | example | DONE | `test/bin/signal_handling_test.dart::U15` |
| A4  | Large command output is captured in O(N) with a bounded tail                | AC-4   | example | DONE | `test/core/test_runner_test.dart::U9` |
| A5  | `<command expected-return="1">` yields `expectedReturnValue == 1`           | AC-5   | example | DONE | `test/configuration/configuration_test.dart::U1` |
| A6  | Quoted and whitespace-padded command text tokenizes to clean argv           | AC-6   | example | DONE | `test/configuration/configuration_test.dart::U5` |

## Inner loop: unit behaviors

### `lib/src/configuration/configuration.dart`

| id  | behavior                                                            | traces     | kind    | state | test |
| --- | ------------------------------------------------------------------- | ---------- | ------- | ----- | ---- |
| U1  | `expected-return="1"` parses as `expectedReturnValue == 1`          | AC-5, AC-7 | example | DONE | `test/configuration/configuration_test.dart` |
| U2  | `expected="1"` still parses (backward compatibility)                | AC-5       | example | DONE | `test/configuration/configuration_test.dart` |
| U3  | Conflicting `expected` and `expected-return` values throw          | AC-5       | example | DONE | `test/configuration/configuration_test.dart` |
| U4  | Equal `expected` and `expected-return` values are accepted          | AC-5       | example | DONE | `test/configuration/configuration_test.dart` |
| U5  | Double-quoted argument stays one argv entry                         | AC-6, AC-7 | example | DONE | `test/configuration/configuration_test.dart` |
| U6  | Single-quoted argument stays one argv entry                         | AC-6       | example | DONE | `test/configuration/configuration_test.dart` |
| U7  | Backslash-escaped space stays inside one argv entry                 | AC-6       | example | DONE | `test/configuration/configuration_test.dart` |
| U8  | Repeated/leading/trailing whitespace collapses; no empty args       | AC-6, AC-7 | example | DONE | `test/configuration/configuration_test.dart` |

### `lib/src/core/test_runner.dart`

| id  | behavior                                                                | traces     | kind   | state | test |
| --- | ----------------------------------------------------------------------- | ---------- | ------ | ----- | ---- |
| U9  | Output capture concatenates chunks in O(N) and keeps a bounded tail     | AC-4       | example | DONE | `test/core/test_runner_test.dart` |
| U10 | Timeout kills grandchildren too (real process tree, POSIX)              | AC-1, AC-7 | example | DONE | `test/core/test_runner_test.dart` |
| U11 | Output printed on failure still shows the captured text                 | AC-4       | example | DONE | `test/core/test_runner_test.dart` |

### `lib/src/core/system_interactions.dart`

| id  | behavior                                                                 | traces     | kind   | state | test |
| --- | ------------------------------------------------------------------------ | ---------- | ------ | ----- | ---- |
| U12 | `killProcessTree` terminates descendants and SIGKILLs SIGTERM-ignorers   | AC-1       | example | DONE | `test/core/system_interactions_test.dart` |

### `lib/src/mutation_test.dart`

| id  | behavior                                                                  | traces     | kind   | state | test |
| --- | ------------------------------------------------------------------------ | ---------- | ------ | ----- | ---- |
| U13 | Original file restored when a mutation run throws (dry == false)          | AC-2, AC-7 | example | DONE | `test/mutation_test_test.dart` |
| U14 | `runMutationTest` awaits the in-flight kill before returning on abort     | AC-1       | example | DONE | `test/mutation_test_test.dart` |

### `bin/mutation_test.dart`

| id  | behavior                                                                  | traces     | kind   | state | test |
| --- | ------------------------------------------------------------------------ | ---------- | ------ | ----- | ---- |
| U15 | SIGTERM registration triggers the same abort path as SIGINT               | AC-3       | example | DONE | `test/bin/signal_handling_test.dart` |

## Invariants and edge cases still to place

- None open; AC-7's coverage items map to U10 (a), U13 (b), U1 (c), U5/U8 (d).

## Out of scope

- Pre-existing `report_data_test.dart` timing flakes (baseline reds, unrelated).
- Streaming fail-fast, parallelism, coverage mapping, cache — separate issues.

## Verification commands

- Single test: `dart test {file} -n "{name}"`
- File: `dart test {file}`
- Full suite: `dart test -j 2`
- Mutation (changed files): null (no tool configured for this package)
