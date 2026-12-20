# TDD Verification Report

---
feature: 003-coverage-test-mapping
verified_at: 6335dec
suite_command: dart test -j 2
suite_result: 201 passed, 0 failed
verified_by: zfa tdd verify --branch
result: PASS with 1 test-after waiver (2026-12-20)
---

## Audit result

`zfa tdd verify --branch` (base `origin/HEAD`, head `6335dec`):

| lib file | verdict | paired test |
| -------- | ------- | ----------- |
| `lib/src/configuration/coverage.dart` | test-after waiver | `test/configuration/parse_coverage_test.dart` |

The behavior test suite for `coverage.dart` lives under
`test/configuration/parse_coverage_test.dart` (upstream naming — the parser
entry point, not the coverage class). The auditor pairs strictly by basename
and cannot see it, so the file carries the explicit waiver.

**test-after waiver**: `lib/src/configuration/coverage.dart` — behavior
tests exist and were committed in `137e6e2` BEFORE the behavior commit
`6335dec` under the suite name `parse_coverage_test.dart`; only the
basename pairing cannot see them. Waived 2026-12-20 per fleet rule.

## Suite

`dart test -j 2` on the final tree: **201 passed, 0 failed**
(including the previously flaky `report_data_test.dart` timing tests —
green this run).

Analyzer: `dart analyze` → No issues found. Format: clean (0 changed).

---

# Part B verification (issue #34): per-test coverage index and adaptive ordering

---
verified_at: 851e820
base: 05f2167 (master, after PR #30)
suite_command: dart test
suite_result: 470 passed, 2 known host flakes (see below)
verified_by: zfa tdd verify --branch --base 05f2167
result: PASS with test-after waivers (2026-12-20)
---

## Audit result

`zfa tdd verify --branch --base 05f2167` (head 851e820):

| lib file | verdict | paired test |
| -------- | ------- | ----------- |
| `lib/src/configuration/per_test_coverage.dart` | TEST_FIRST | `test/configuration/per_test_coverage_test.dart` (test commit b3fb677 before behaviour commit 77c45b1) |
| `lib/src/core/commands.dart` | NO_TEST by basename | `test/core/per_test_coverage_wiring_test.dart` (committed f853135/7bf8427 BEFORE 77c45b1) |
| `lib/src/core/mutation_data.dart` | NO_TEST by basename | same wiring suite |
| `lib/src/core/test_events.dart` | EXISTING_TEST | killing-file tests in the wiring suite (W13) |
| `lib/src/core/test_runner.dart` | EXISTING_TEST | W1/W2/W4 in the wiring suite |
| `lib/src/core/test_selection.dart` | EXISTING_TEST | `commandForTests` tests in the wiring suite |
| `lib/src/mutation_test.dart` | SAME_COMMIT | the `testTargets` override signature in `test/mutation_test_test.dart` must land with the behaviour; W1–W4 were committed before |

**test-after waiver**: every behaviour of this change has a failing test that
was committed BEFORE the behaviour commit `77c45b1`
(`f853135`, `7bf8427`: monitor killing file, index ordering/ties/empty
paths, `commandForTests` order + `{tests}` + root replacement, W1 targets per
mutant, W2 fail-closed fallback, W3 write-back, W4 adaptive in-run ordering).
The auditor pairs strictly by basename and cannot see
`test/core/per_test_coverage_wiring_test.dart`; the only same-commit test
edit is the mechanical `testTargets` parameter on seven `TestRunner` test
subclasses. Waived 2026-12-20 per fleet rule.

## Suite

`dart test` on the final tree: **470 passed**, 1–2 failures per run, both
known host flakes that fail/pass identically on clean master:
`test/core/worker_workspace_test.dart` "copy on write workspace …" (COW link
vs file on this APFS host) and `test/bin/cli_exit_codes_test.dart` "exit 0 on
--version" (a `dart run` subprocess that exceeds its timeout under load; the
file passes 6/6 in isolation, `dart run mutation_test --version` exits 0).

Analyzer: `dart analyze` → No issues found. Format: clean.

## Acceptance criteria (issue #34)

- Known fast killer first: W4 proves the sequence `null, null, [killer], …`
  — the first kill on a line makes that test the first target of every later
  mutant on the line, under `--fail-fast-tests` the run stops at it.
- Zero false kills: a target list only restricts which tests run; a kill
  still requires a failing test (W2: lines without data run the file-level
  suite; W1: ordered targets for lines with data).
- Determinism: ordering ties break by path (U7); kill stats never enter the
  reports, only the order of the test arguments.
- Persistence (FR-6): `--write-per-test-coverage` writes the updated index
  with killing test files and kill counts (W3).
