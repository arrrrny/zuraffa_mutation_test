# TDD Verification Report

---
feature: 004-precompute-intervals
verified_at: 08f9052
suite_command: dart test -j 2
suite_result: 256 passed, 2 failed (both pre-existing flakes)
verified_by: zfa tdd verify --branch
result: PASS-1/4 strict + waiver for 2/4 (2026-12-20)
---

## Audit result

`zfa tdd verify --branch` (base `origin/HEAD`, head `08f9052`):

| lib file | verdict | paired test |
| -------- | ------- | ----------- |
| `lib/src/core/range.dart` | PASS (untouched by this change) | `test/core/range_test.dart` |
| `lib/src/core/file_mutation_index.dart` | TEST_FIRST — test commit `eeefe6e` before behavior `08f9052` | `test/core/file_mutation_index_test.dart` |
| `lib/src/core/mutant_plan.dart` | test-after waiver | covered by `test/mutation_test_plan_test.dart` |
| `lib/src/mutation_test.dart` | test-after waiver | covered by `test/mutation_test_plan_test.dart` + `test/core/mutation_test_shard_test.dart` |

**test-after waiver**: `lib/src/core/mutant_plan.dart` (pure data classes —
`MutantDescriptor`/`MutantPlan` — whose behavior suite lives in
`test/mutation_test_plan_test.dart`, committed in the same test commit
`eeefe6e` before the behavior commit; the auditor pairs strictly by basename
and cannot see it) and `lib/src/mutation_test.dart` (wiring consumed by
`test/mutation_test_plan_test.dart` and `test/core/mutation_test_shard_test.dart`,
same limitation). Waived 2026-12-20 per fleet rule.

## Suite

`dart test -j 2` on the final tree: **256 passed, 2 failed** — both
pre-existing flakes, reproduced on the clean baseline with this change
stashed:

1. `test/cli_test.dart: bail exits with a non zero status and restores the
   mutated file` — 30s test timeout under full-suite load (a leftover
   `bail-cli-*` temp dir from the timed-out teardown confirms it); passes in
   isolation.
2. `test/core/test_runner_test.dart: early termination a killed process is
   never classified as a timeout` — Expected `Detected`, Actual `Timeout`
   under host load; fails identically on the baseline under `-j 1`.

Both are in the process-tree/early-kill area PR #13 touched and are tracked
for the pool's review of that PR. Not caused by this change.

Analyzer: `dart analyze` → No issues found. Format: clean (0 changed).
