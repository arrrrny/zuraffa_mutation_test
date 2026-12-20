---
feature: 007-cache-digest-scope
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 4
updated_at: 18b6577
suite_baseline: green
---

# Test List: Scope the mutant cache environment digest via the import graph

## Outer loop: acceptance behaviors

| id  | behavior | traces | kind | state | test |
| --- | --- | --- | --- | --- | --- |
| A1  | Unrelated lib/test edit keeps the cache hits of an unchanged file (imports selection) | FR-3, FR-6 | e2e | DONE | test/core/cache_scope_e2e_test.dart |
| A2  | Dependency edit, impacted test edit and test helper edit miss; lock/command/SDK edits miss | FR-4 | e2e | DONE | test/core/cache_scope_e2e_test.dart, test/core/mutant_cache_test.dart |
| A3  | `--select-tests=none` keeps the global digest and still hits on an identical run | FR-7 | e2e | DONE | test/core/cache_scope_e2e_test.dart |
| A4  | Unit coverage of closure, scope, fallbacks and per-file digest stability | FR-1..FR-5 | unit | DONE | see U rows |

## Inner loop: unit behaviors

| id  | behavior | traces | state | test |
| --- | --- | --- | --- | --- |
| U1  | `transitiveDependencies` = sorted forward closure minus the target | FR-1 | DONE (18b6577) | test/core/import_graph_test.dart |
| U2  | `hasUnresolvedDependencies` true for a missing imported file or an unparsed target | FR-2 | DONE (18b6577) | test/core/import_graph_test.dart |
| U3  | `cacheScopeFor` returns deps + impacted tests incl. their own import closure (lib + helpers) | FR-3 | DONE (18b6577) | test/core/test_selection_test.dart |
| U4  | `cacheScopeFor` null: selection none / non-test command / missing dep / always-run glob without matches | FR-3 | DONE (18b6577) | test/core/test_selection_test.dart |
| U5  | `canScopeCache` requires every command to be an import-selected test command | FR-6 | DONE (18b6577) | test/core/test_selection_test.dart |
| U6  | `scopedTo` changes the digest only through its two inputs and keeps global parts | FR-4 | DONE (18b6577) | test/core/mutant_cache_test.dart |
| U7  | `MutantSession(environmentFor:)` hits across an unrelated global change, misses on a per-file change, global when null | FR-5 | DONE (18b6577) | test/core/mutant_cache_test.dart |

## Invariants

- Fail closed to the full-tree digest on any doubt.
- The journal stores the per-file digest; resume semantics unchanged.
