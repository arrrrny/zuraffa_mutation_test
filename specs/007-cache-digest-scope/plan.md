# Plan: 007-cache-digest-scope

## Context

The cache already has a clean seam: `MutantSession.lookup/record` take
`environment.digest` (journal) and `mutantCacheKey(..., environment)`. The
selection engine already owns an `ImportGraph` with forward (`_dependencies`)
and reverse (`_dependents`) edges. The change adds a forward-closure query to
the graph, a scope query to the engine, a per-file environment constructor,
and a per-file resolver on the session.

## Design

1. `lib/src/core/import_graph.dart`
   - `_missing: Set<String>` populated in `_addDependency` when the target is
     not a file. `transitiveDependencies(target)` = BFS over `_dependencies`
     from the normalized target, minus the target, sorted. `hasUnresolvedDependencies(target)`
     = target not parsed, or any visited node in `{target} ∪ closure` has an
     edge into `_missing`.
2. `lib/src/core/test_selection.dart`
   - `class CacheScope { final List<String> dependencies; final List<String> tests; }`
   - `CacheScope? cacheScopeFor(Command command, String targetFile)`: guards
     (`effectiveSelection == imports`, `_isTestCommand`, graph built), then
     `hasUnresolvedDependencies(targetFile)` → null; `impactedTests` → for
     each test `transitiveDependencies(test)` union; unresolved on any test →
     null; always-run matcher with zero matches → null.
   - `bool canScopeCache(Configuration)` helper: every command is a test
     command with effective selection `imports`.
3. `lib/src/core/mutant_cache.dart`
   - `CacheEnvironment.scopedTo({dependencies, tests})` → copy with the two
     digests replaced (digest recomputed lazily).
   - `String filesDigest(SystemInteractions, Iterable<String>)` (sorted,
     normalized, content hashed) exported for the wiring.
   - `MutantSession({..., CacheEnvironment Function(String file)? environmentFor})`;
     `lookup`/`record` use `_environmentFor(file)`.
4. `lib/src/mutation_test.dart`
   - `TestSelectionEngine? _cacheScopeEngine` built once per configuration;
     `_environmentForFile(configuration, file)` memoized in
     `Map<String, CacheEnvironment>`; when `canScopeCache` is false → global.
   - `MutantSession(environmentFor: ...)` in `plan()`. Verbose line once per
     run stating whether scoping is active and why not, if not.

## Risks / trade-offs

- Correctness is conservative: any doubt (missing file, unknown glob, non-test
  command, selection off) → full-tree digest. A stale hit is therefore only
  possible if the static graph misses a real coupling, which is the same
  assumption `--select-tests=imports` already makes for *running* tests.
- Graph build cost: one extra parse of lib/ + test roots when the cache is
  enabled and scoping is possible; skipped otherwise.

## Test strategy

Red first: graph closure/unresolved (`import_graph_test.dart`), engine scope
(`test_selection_test.dart`), session per-file environment
(`mutant_cache_test.dart`), end-to-end hit/miss/fallback through
`MutationTest` with a real temp cache dir (`cache_scope_e2e_test.dart`).
