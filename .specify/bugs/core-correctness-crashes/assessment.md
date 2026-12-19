# Bug Assessment: Correctness and crash bugs in PathMatcher, ProgressBar, MutationIterator, MutatedLine.toHTML(), SystemInteractions

- **Slug**: core-correctness-crashes
- **Created**: 2026-12-19
- **Source**: https://github.com/arrrrny/zuraffa_mutation_test/issues/11
- **Verdict**: valid — all six claims verified against the live source
- **Severity**: high (P0) — PathMatcher/ProgressBar crashes abort healthy runs

## Report

Every cited location re-verified in this clone before fixing:

1. `path_matcher.dart:17-23` — `directoryBeforeFirstWildcard`: `end = patternParts[0].lastIndexOf('/')` is `-1` for `foo*.dart` → `substring(0, -1)` throws `RangeError`.
2. `path_matcher.dart:81-138` + `:33` — `matches` checks `> 0` where `>= 0` is required (`:98-104`, `:117`), has no backtracking for `**`/`*`, and the traversal guard `normalized.contains('/..')` misses a leading `../`.
3. `progress_bar.dart:37-38,58-65` — `maximum == 0` gives `0/0 = NaN`; `clamp` keeps NaN; `(space * progress).truncate()` throws `UnsupportedError`. `textLength >= width` throws `MutationError` from `toString()`.
4. `mutation_iterator.dart:21-28,46-56` — one `final MutatedCode _currentMutation` is mutated per `moveNext()`; `current` aliases it, so materialized lists contain N references to the last state.
5. `mutated_line.dart:49-55,57-84` — `toHTML` passes `escape: false` into both formatters, which then skip `_escapeChars`.
6. `system_interactions.dart:69-88` (read on master) — the per-file `for (var pat in patterns)` keeps appending on every match (no `break`), and `listSync` results are never sorted.

## Symptom

Wildcard configs crash the configuration load (`RangeError`), glob matching silently misses valid files (leading-`../` paths bypass the traversal guard too), a run aborts with `MutationError` when the terminal is narrow or counts are large, collected mutation lists are all the same final object, HTML reports are corrupted by unescaped Dart generics/operators (injection risk), and directory listings are duplicated and non-deterministic.

## Reproduction

- `PathMatcher('foo*.dart', false).directoryBeforeFirstWildcard` → RangeError.
- `PathMatcher('lib/**/foo.dart', false).matches('lib/foo/foo.dart')` → false (should be true).
- `PathMatcher('../outside.dart', false)` → no MutationError (should throw).
- `ProgressBar(0).toString()` → UnsupportedError.
- `ProgressBar(1, width: 5).toString()` → MutationError.
- `mutation.allMutations(text, ...).toList()` → every element identical.
- `MutatedLine(...).toHTML()` with `List<int>` source → raw `<int>` tag.
- `listDirectoryContents(dir, false, [p1, p2])` with a file matching both → duplicated entry; order unsorted.

## Suspected Code Paths

`lib/src/configuration/path_matcher.dart`, `lib/src/core/progress_bar.dart`,
`lib/src/core/mutation_iterator.dart`, `lib/src/core/mutated_line.dart`,
`lib/src/core/system_interactions.dart`.

## Root Cause Hypothesis

The matcher was written as a greedy single-pass scanner assuming a leading path segment and no index-0 matches; the progress bar assumes positive maximum and wide terminals; the iterator reuses one instance for allocation efficiency (observable aliasing); the HTML formatter's `escape` parameter defaults were wired backwards at the call site; the directory lister lacks dedupe/sort.

## Proposed Remediation

1. `directoryBeforeFirstWildcard`: `end < 0 ? '.' : patternParts[0].substring(0, end)`.
2. `matches`: rewrite as an anchored DP/backtracking glob matcher over `patternParts` (`*` = one path segment, `**` = any number of segments), returning exact matches; reject leading `..` segments in the constructor.
3. `ProgressBar`: guard `maximum <= 0` (progress 1.0 when current >= maximum else 0.0; never NaN); when `textLength >= width` degrade (compact bar with no bar area) instead of throwing.
4. `MutationIterator`: allocate a fresh `MutatedCode`/`MutatedLine` per `moveNext()`.
5. `MutatedLine.toHTML`: pass `escape: true` in both formatters (or escape unconditionally inside them).
6. `listDirectoryContents`: `break` after the first matching pattern per file; `sort()` the result.

## Risks & Considerations

- PathMatcher is used by configuration validation and file selection; behavior changes must keep all existing path_matcher tests green (they pin current semantics).
- ProgressBar rendering is pinned by progress_bar_test.dart and app_progress_bar_test.dart.
- MutationIterator is consumed by `Mutation.allMutations` and the mutation data path (`full_test.dart` runs real sweeps).

## Open Questions

- None blocking.
