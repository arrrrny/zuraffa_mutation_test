# Bug Issue: Correctness and crash bugs in PathMatcher, ProgressBar, MutationIterator, MutatedLine.toHTML(), SystemInteractions

- **Slug**: core-correctness-crashes
- **Fetched**: 2026-12-19
- **Issue**: 11
- **URL**: https://github.com/arrrrny/zuraffa_mutation_test/issues/11
- **State**: open
- **Severity**: unknown
- **Author**: arrrrny (Ahmet TOK)
- **Labels**: bug

## Body

Line-by-line code quality audit of `mutation_test 1.8.1` uncovered six concrete correctness and crash bugs across core and reporting modules:

1. **`PathMatcher.directoryBeforeFirstWildcard` crashes with `RangeError`** (`lib/src/configuration/path_matcher.dart:17-23`): for patterns without a leading slash before the first wildcard (e.g. `foo*.dart`), `lastIndexOf('/')` returns `-1` and `substring(0, -1)` throws an uncaught `RangeError`.
2. **`PathMatcher.matches` fails at offset 0, lacks wildcard backtracking, and misses leading `../`** (`path_matcher.dart:30, 88-121`): `nextDirectory > 0` / `nextMatch > 0` instead of `>= 0`; greedy single-pass `indexOf` with no backtracking so `lib/**/foo.dart` fails on `lib/foo/foo.dart` and `a/**/b/*.dart` fails on `a/b/c/b/x.dart`; `normalized.contains('/..')` misses leading `../outside.dart`.
3. **`ProgressBar` crashes on `maximum == 0` and narrow/overflowing widths** (`progress_bar.dart:35, 57`): `(0.0/0.0).clamp(0.0, 1.0)` is `NaN` and `(space * progress).truncate()` throws `UnsupportedError`; when `textLength >= width` `toString()` throws `MutationError`, aborting a healthy mutation run.
4. **`MutationIterator` aliases a single mutable `MutatedCode` across iterations** (`mutation_iterator.dart:20-58`): `_currentMutation` is mutated in place, so `allMutations(...).toList()` yields a list where every element points at the final mutation.
5. **`MutatedLine.toHTML()` does not HTML-escape source code** (`mutated_line.dart:49-83`): `_formatRemoved(false)` / `_formatAdded(false)` never escape, so `List<String>`, `Map<String, int>`, `<`, `>`, `&&` corrupt the HTML DOM (and allow injection).
6. **`SystemInteractions.listDirectoryContents` duplicates files and is non-deterministic** (`system_interactions.dart:68-87`): a file matching multiple patterns is appended once per pattern (no `break`), and `listSync` order is filesystem-dependent.

## Acceptance Criteria

- [ ] `PathMatcher('foo*.dart', false).directoryBeforeFirstWildcard` returns `'.'` without throwing `RangeError`.
- [ ] `PathMatcher.matches` handles index-0 matches, backtracking cases (`lib/**/foo.dart` ~ `lib/foo/foo.dart`, `a/**/b/*.dart` ~ `a/b/c/b/x.dart`), and rejects leading `../` traversal.
- [ ] `ProgressBar(0).toString()` never throws `UnsupportedError` (NaN), and a width smaller than the suffix text degrades cleanly without `MutationError`.
- [ ] `mutation.allMutations(...).toList()` returns distinct `MutatedCode` instances with independent `text`/`line`.
- [ ] `MutatedLine.toHTML()` escapes `<`, `>`, `&` and quotes so `if (a < b && c > d) List<int>` renders valid HTML without unescaped tags.
- [ ] `listDirectoryContents` adds each matching file at most once and returns sorted deterministic paths.
- [ ] Regression unit tests cover all six fixes and pass under `dart test`.

## Comments

None.
