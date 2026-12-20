# Cycle Log: 007-cache-digest-scope

Append only. Newest last.

## Baseline

- suite: `dart test` -> green on origin/master (05f2167) modulo known host flakes
- commit: 05f2167

- cycle 1 (red): `21131c0` -> `dart analyze` reports 29 errors, all missing
  symbols: `transitiveDependencies`, `hasUnresolvedDependencies`,
  `CacheScope`, `cacheScopeFor`, `canScopeCache`, `scopedTo`,
  `scopedFilesDigest`, `MutantSession(environmentFor:)`; the e2e file fails
  to compile for the same reason.
- cycle 2 (green): `18b6577` -> `dart test test/core/import_graph_test.dart
  test/core/test_selection_test.dart test/core/mutant_cache_test.dart
  test/core/cache_scope_e2e_test.dart test/core/incremental_run_test.dart`
  -> 68 passed, 2 failed on the expectations themselves: the tests' closure
  legitimately contains the lib files they import (that is what makes a
  test-side change visible to the digest) and the always-run glob used a
  form the PathMatcher does not support.
- cycle 3 (green): `9c7eb2f` expectations corrected -> 70/70 pass,
  `dart analyze` -> No issues found. A1 (unrelated edit keeps every hit),
  A2 (dependency edit and test helper edit miss), A3 (`none` keeps the global
  digest) pass end to end against a real cache directory.
