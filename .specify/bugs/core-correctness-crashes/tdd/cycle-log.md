# Cycle Log: core-correctness-crashes

Append only. Newest last. Every entry's `red` block is the evidence that the test
existed and failed before the implementation.

## Baseline

- suite: `dart test -j 2` -> green except the two known `report_data_test.dart`
  timing flakes (assert `Elapsed: 0:00:00` under pool-host load; predate this
  work, recorded in the #8 branch baseline too)
- commit: `47674ad`
- recorded: cycle 0, before any change

## Cycle 1: PathMatcher (RangeError, offset 0, backtracking, ../ guard)

- tests: `test/configuration/path_matcher_test.dart` (4 new regression tests)
- red: `dart test test/configuration/path_matcher_test.dart`
  -> `+25 -3`:
  - `directoryBeforeFirstWildcard returns . without a slash`:
    `RangeError (end): Invalid value: Not in inclusive range 0..3: -1`
  - `matches when the next token starts at offset 0`: `Expected: true Actual: false`
  - `rejects leading ../ traversal paths`: `Expected: throws MutationError`
  - the issue's two backtracking examples passed greedily pre-fix; a genuine
    backtracking case was added (`**/x.dart` vs `a/x.dart/x.dart`)
- green: anchored memoized DP matcher + `end < 0 ? '.' : ...` + `..` segment
  guard. Re-run -> `+28: All tests passed!` (all 24 pinned semantics kept)
- commit: `4d91f3c` (tests), `3d5c4d5` (fix)

## Cycle 2: ProgressBar total/width safety

- tests: `test/core/progress_bar_test.dart` (5 new)
- red: `ProgressBar(0)` -> `UnsupportedError` (NaN truncate);
  `ProgressBar(10000, width: 10)` -> `MutationError: Progress bar is too small!
  width: 10 text width: 16`
- green: `maximum <= 0` progress guard + narrow-width degradation to compact
  text. Cycle file runs -> all passed
- commit: `00c5d68` (tests), `4228bd3` (fix)

## Cycle 3: MutationIterator aliasing

- tests: `test/core/mutation_iterator_test.dart` (new)
- red: `Expected: <4> Actual: <1>` distinct-text count — every materialized
  element aliased the single mutable `_currentMutation`
- green: fresh `MutatedCode` per `moveNext()`; `current` returns the
  per-iteration instance. Re-run -> passed
- commit: `00c5d68` (tests), `4228bd3` (fix)

## Cycle 4: MutatedLine.toHTML escaping

- tests: `test/core/mutated_line_test.dart` (new; first fixture produced an
  empty line body because `MutatedLine` slices per rendered line — corrected
  to real per-line content before the fix)
- red: `Expected: not contains '<int>'` (raw generic reached the DOM;
  verified against the live formatter with a `tool/` probe, then removed)
- green: `_escapeChars` non-markdown branch now returns
  `escapeCharsForHtml(text)`. Re-run -> passed
- commit: `00c5d68` (tests), `4228bd3` (fix)

## Cycle 5: listDirectoryContents dedupe + sort

- tests: `test/core/system_interactions_test.dart` (2 new; the dedupe fixture
  corrected to two suffix patterns so the same file genuinely matches both)
- red: `Expected: <1> Actual: <2>` (duplicate entry);
  `Expected: ['a.dart','b.dart','c.dart'] Actual: ['c.dart','b.dart','a.dart']`
- green: set-based dedupe + pattern `break` + sorted result. Re-run -> passed
- commit: `00c5d68` (tests), `4228bd3` (fix)

## Notes and deviations

- `killProcessTree` tests are not part of this branch: they landed in #8's PR
  (`test/core/system_interactions_test.dart` on that branch). This branch
  keeps the file's pre-#8 state to avoid a cross-PR conflict.
- Full suite evidence recorded in the PR body.
