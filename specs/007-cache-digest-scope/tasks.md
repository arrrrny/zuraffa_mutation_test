# Tasks: 007-cache-digest-scope

- [x] T1 red: `ImportGraph.transitiveDependencies` / `hasUnresolvedDependencies` tests
- [x] T2 red: `TestSelectionEngine.cacheScopeFor` tests (scope, helpers closure, fallbacks) and `canScopeCache`
- [x] T3 red: `MutantSession(environmentFor:)` and `CacheEnvironment.scopedTo` tests
- [x] T4 red: end-to-end `cache_scope_e2e_test.dart` (unrelated edit hit, dep edit miss, test helper edit miss, `none` fallback)
- [x] B1 behavior: `ImportGraph` closure + unresolved tracking (FR-1, FR-2)
- [x] B2 behavior: `CacheScope`, `cacheScopeFor`, `canScopeCache` (FR-3)
- [x] B3 behavior: `CacheEnvironment.scopedTo`, `filesDigest`, `MutantSession.environmentFor` (FR-4, FR-5)
- [x] B4 behavior: `MutationTest` wiring with memoized per-file environments and the all-commands gate (FR-6, FR-7)
- [x] D1 docs: README cache section, CHANGELOG entry
- [x] V1 `zfa tdd verify --branch`, `tdd/verification.md`
