# TDD Verification Report: 007-cache-digest-scope

---
feature: 007-cache-digest-scope
verified_at: 7e840ce
base: 05f2167
suite_command: dart test
suite_result: 4 CLI/subprocess flakes pass in isolation; COW test fails identically on clean master
verified_by: zfa tdd verify --branch --base 05f2167
result: PASS with 1 test-after waiver (2026-12-20)
---

## Audit result

`zfa tdd verify --branch --base 05f2167`:

| lib file | verdict | paired test |
| --- | --- | --- |
| `lib/src/core/import_graph.dart` | TEST_FIRST | `test/core/import_graph_test.dart` (red commit 21131c0 before behaviour 18b6577) |
| `lib/src/core/mutant_cache.dart` | TEST_FIRST | `test/core/mutant_cache_test.dart` (same order) |
| `lib/src/core/test_selection.dart` | TEST_FIRST | `test/core/test_selection_test.dart` (same order) |
| `lib/src/mutation_test.dart` | EXISTING_TEST | `test/mutation_test_test.dart` untouched; wiring covered by `test/core/cache_scope_e2e_test.dart` (committed 21131c0 before 18b6577) |

**test-after waiver**: `lib/src/mutation_test.dart` — the per-file cache
resolver is covered by `test/core/cache_scope_e2e_test.dart` (A1–A3), committed
in `21131c0` BEFORE the behaviour commit `18b6577`; the auditor pairs strictly
by basename and cannot see that suite. The follow-up `7e840ce` keeps the scope
state per input configuration and is covered by the same e2e suite plus the
70 focused tests. Waived 2026-12-20 per fleet rule.

## Suite

`dart test` on the final tree: all failures are known host flakes, verified:

- `test/cli_test.dart` (2) and `test/bin/cli_exit_codes_test.dart` (2):
  `dart run` subprocesses that exceed their 30 s timeout under load. The two
  files pass **11/11 in isolation**.
- `test/core/worker_workspace_test.dart` COW test: fails **identically on
  clean master** (APFS copy-on-write link vs file on this host), pre-existing.

`dart analyze` → No issues found. `dart format --set-exit-if-changed .` → clean.
Focused suites: 70/70 pass (`import_graph`, `test_selection`, `mutant_cache`,
`cache_scope_e2e`, `incremental_run`).

## Acceptance criteria (issue #33)

- **A1** unrelated lib/test edit keeps cached hits: `cache_scope_e2e_test.dart`
  "an unrelated lib edit keeps every cache hit" — second run reports
  `cacheMisses == 0`, `cacheHits == total`.
- **A2** dependency edit / impacted test helper edit / lock / command / SDK /
  tool version invalidate: e2e "an edited dependency invalidates the cache"
  and "an edited test helper invalidates the cache"; global-input invariance
  covered by the existing `mutant_cache_test.dart` environment tests.
- **A3** `--select-tests=none` keeps the full-tree digest: e2e "with
  select-tests=none an unrelated edit still invalidates" (identical run hits,
  unrelated edit misses).
- **A4** unit tests: closure + unresolved (`import_graph_test.dart`), scope +
  fallback matrix + gate (`test_selection_test.dart`), `scopedTo` and
  `environmentFor` (`mutant_cache_test.dart`).

## Additional correctness fix

`7e840ce` keeps the cache scope state **per input configuration**: a run may
process several XML documents with different test commands, and the global
environment, graph engine and per-file memo must not leak between them.
