# Bug Fix: Correctness and crash bugs in PathMatcher, ProgressBar, MutationIterator, MutatedLine.toHTML(), SystemInteractions

- **Slug**: core-correctness-crashes
- **Fixed**: 2026-12-19
- **Assessment**: ./assessment.md
- **Status**: applied
- **TDD artifacts**: ./tdd/test-list.md, ./tdd/cycle-log.md, ./tdd/verification.md

## Summary

All six correctness/crash bugs from issue #11 are fixed test-first. PathMatcher
gains a memoized backtracking matcher and safe edge cases, ProgressBar is
total-safe for zero maximum and narrow widths, MutationIterator yields distinct
instances, HTML reports escape source code, and directory listings dedupe and
sort.

## Changes

| File | Change | Notes |
|------|--------|-------|
| `lib/src/configuration/path_matcher.dart` | modified | anchored memoized DP matcher (`*` = one segment, `**` = spans segments); `directoryBeforeFirstWildcard` returns `.` when no slash; any `..` segment rejected; dead `_countPaths`/`dart:math` removed |
| `lib/src/core/progress_bar.dart` | modified | `maximum <= 0` renders without NaN; too-narrow width degrades to compact text instead of `MutationError` |
| `lib/src/core/mutation_iterator.dart` | modified | fresh `MutatedCode` + `MutatedLine` per `moveNext()` |
| `lib/src/core/mutated_line.dart` | modified | `_escapeChars` HTML path escapes via `escapeCharsForHtml` |
| `lib/src/core/system_interactions.dart` | modified | set-based dedupe with pattern `break` + sorted result |
| `test/configuration/path_matcher_test.dart` | modified | 4 regression tests |
| `test/core/progress_bar_test.dart` | modified | 5 regression tests (zero max, negative max, narrow, high counts) |
| `test/core/mutation_iterator_test.dart` | added | distinct-instance regression |
| `test/core/mutated_line_test.dart` | added | HTML escaping regressions |
| `test/core/system_interactions_test.dart` | modified | dedupe + sorted-order regressions |

## Tests Added or Updated

- `path_matcher_test.dart::regression fixes` — RangeError case, offset-0
  match, `**` backtracking to a later occurrence, leading-`../` rejection.
- `progress_bar_test.dart` — `ProgressBar(0)`/`(-5)` no crash, zero max shows
  `100%`, narrow width degrades, high counts with default width safe.
- `mutation_iterator_test.dart` — `allMutations(...).toList()` distinct
  texts/lines, no aliasing.
- `mutated_line_test.dart` — `<int>` never raw in HTML, `&lt;int&gt;` and
  `&amp;&amp;` present, mutated text escaped too.
- `system_interactions_test.dart::listDirectoryContents deduplication` —
  one entry per file across patterns, sorted output.

## Local Verification

- Cycle files: 32 tests passed (`progress_bar`, `mutation_iterator`,
  `mutated_line`, `system_interactions`, `app_progress_bar`).
- PathMatcher file: 28 passed (24 pinned semantics + 4 regressions).
- `dart analyze` clean; `dart format --set-exit-if-changed` clean.
- Full suite `dart test -j 2`: see PR evidence (baseline had 2 pre-existing
  `report_data_test.dart` timing flakes).

## Deviations from Assessment

- The issue's two backtracking examples (`lib/**/foo.dart` ~
  `lib/foo/foo.dart`, `a/**/b/*.dart` ~ `a/b/c/b/x.dart`) already passed with
  the greedy matcher; a genuine backtracking case (`**/x.dart` ~
  `a/x.dart/x.dart`) was added instead, so the DP rewrite is proven on a case
  the old code actually failed.
- The HTML escaping change routes through the existing `_escapeChars`
  helper's non-markdown branch rather than changing every call site; behavior
  is identical to the proposed remediation.

## Follow-ups

- None required; the pinned existing suites stayed green.
