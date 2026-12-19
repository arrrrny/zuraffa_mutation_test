# TDD Verification: core-correctness-crashes

- **Verified**: 2026-12-19
- **Tool**: `zfa tdd verify --branch` (deterministic audit, head a740cf8)
- **Verdict**: PASS — 5/5 lib files test-first

## Audit output

```
zfa tdd verify --branch (origin/HEAD..a740cf8)
  TEST_FIRST    lib/src/configuration/path_matcher.dart  test commit 4d91f3c before behaviour commit 3d5c4d5 (test/configuration/path_matcher_test.dart)
  TEST_FIRST    lib/src/core/mutated_line.dart  test commit 00c5d68 before behaviour commit a740cf8 (test/core/mutated_line_test.dart)
  TEST_FIRST    lib/src/core/mutation_iterator.dart  test commit 00c5d68 before behaviour commit a740cf8 (test/core/mutation_iterator_test.dart)
  TEST_FIRST    lib/src/core/progress_bar.dart  test commit 00c5d68 before behaviour commit a740cf8 (test/core/progress_bar_test.dart)
  TEST_FIRST    lib/src/core/system_interactions.dart  test commit 00c5d68 before behaviour commit a740cf8 (test/core/system_interactions_test.dart)
zfa tdd verify --branch: PASS (5/5 lib file(s) test-first, base origin/HEAD, head a740cf8)
```

## Suite evidence

- Full suite `dart test -j 2`: see the PR body (baseline carried two
  pre-existing `report_data_test.dart` timing flakes).
- All new regression tests green; `dart analyze` clean;
  `dart format --set-exit-if-changed` clean.

## Test-first history

- `4d91f3c` red PathMatcher tests → `3d5c4d5` PathMatcher fix
- `00c5d68` red core tests → `a740cf8` core fixes
