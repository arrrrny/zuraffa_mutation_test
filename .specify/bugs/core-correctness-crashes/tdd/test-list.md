---
feature: core-correctness-crashes
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 7
planned_at: 47674ad
updated_at: 4228bd3
suite_baseline: red
---

# Test List: Correctness and crash bugs in PathMatcher, ProgressBar, MutationIterator, MutatedLine.toHTML(), SystemInteractions

Baseline note: `report_data_test.dart` timing flakes (assert `Elapsed:
0:00:00` under pool-host load) predate this bug — recorded at baseline.

## Outer loop: acceptance behaviors

| id  | behavior                                                                        | traces | kind   | state | test |
| --- | ------------------------------------------------------------------------------- | ------ | ------ | ----- | ---- |
| A1  | `PathMatcher('foo*.dart').directoryBeforeFirstWildcard` returns `.`            | AC-1   | example | DONE | `test/configuration/path_matcher_test.dart` |
| A2  | matches() handles offset-0, backtracking, and rejects leading `../`            | AC-2   | example | DONE | `test/configuration/path_matcher_test.dart` |
| A3  | ProgressBar never throws on maximum 0 / negative / narrow width                 | AC-3   | example | DONE | `test/core/progress_bar_test.dart` |
| A4  | `allMutations(...).toList()` yields distinct instances                          | AC-4   | example | DONE | `test/core/mutation_iterator_test.dart` |
| A5  | toHTML escapes `<`, `>`, `&` so generics cannot corrupt the DOM                 | AC-5   | example | DONE | `test/core/mutated_line_test.dart` |
| A6  | listDirectoryContents dedupes multi-pattern matches and sorts                   | AC-6   | example | DONE | `test/core/system_interactions_test.dart` |
| A7  | Regression tests cover all six fixes and pass under `dart test`                 | AC-7   | example | DONE | the five files above |

## Inner loop: unit behaviors

| id  | behavior                                                                   | traces | kind   | state | test |
| --- | -------------------------------------------------------------------------- | ------ | ------ | ----- | ---- |
| U1  | `directoryBeforeFirstWildcard` without slash returns `.` not RangeError    | AC-1   | example | DONE | `test/configuration/path_matcher_test.dart` |
| U2  | `*` accepts a next token found at offset 0                                  | AC-2   | example | DONE | `test/configuration/path_matcher_test.dart` |
| U3  | `**` backtracks to a later occurrence when the greedy match dead-ends      | AC-2   | example | DONE | `test/configuration/path_matcher_test.dart` |
| U4  | A leading `..` segment throws MutationError                                 | AC-2   | example | DONE | `test/configuration/path_matcher_test.dart` |
| U5  | `ProgressBar(0).toString()` returns a String without NaN                    | AC-3   | example | DONE | `test/core/progress_bar_test.dart` |
| U6  | `ProgressBar(0)` renders 100%                                               | AC-3   | example | DONE | `test/core/progress_bar_test.dart` |
| U7  | `ProgressBar(-5)` renders without throwing                                  | AC-3   | example | DONE | `test/core/progress_bar_test.dart` |
| U8  | Narrow width degrades to text instead of MutationError                      | AC-3   | example | DONE | `test/core/progress_bar_test.dart` |
| U9  | High counts (10000/10000) with default width render                         | AC-3   | example | DONE | `test/core/progress_bar_test.dart` |
| U10 | Iterated mutations keep independent `text`                                  | AC-4   | example | DONE | `test/core/mutation_iterator_test.dart` |
| U11 | HTML output contains `&lt;int&gt;`, `&amp;&amp;`, never raw `<int>`         | AC-5   | example | DONE | `test/core/mutated_line_test.dart` |
| U12 | Mutated text is escaped as well                                             | AC-5   | example | DONE | `test/core/mutated_line_test.dart` |
| U13 | Multi-pattern match adds the file once                                      | AC-6   | example | DONE | `test/core/system_interactions_test.dart` |
| U14 | Directory listing is sorted                                                 | AC-6   | example | DONE | `test/core/system_interactions_test.dart` |

## Invariants and edge cases still to place

- None open; all acceptance criteria map to tests.

## Out of scope

- `report_data_test.dart` timing flakes (pre-existing baseline reds).
- `killProcessTree` tests (land in #8's PR to avoid a cross-PR conflict).

## Verification commands

- Single test: `dart test {file} -n "{name}"`
- File: `dart test {file}`
- Full suite: `dart test -j 2`
- Mutation (changed files): null (no tool configured for this package)
