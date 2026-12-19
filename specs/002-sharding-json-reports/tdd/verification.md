# TDD Verification Report

---
feature: 002-sharding-json-reports
verified_at: 88f8367
suite_command: dart test -j 2
suite_result: 205 passed, 1 failed (pre-existing timing flake)
verified_by: zfa tdd verify --branch --base 6a40bc8
result: PASS-3/7 + waiver for 4/7 (see below)
---

## Audit result

`zfa tdd verify --branch --base 6a40bc8` (head `88f8367`):

| lib file | verdict | paired test |
| -------- | ------- | ----------- |
| `lib/src/core/shard.dart` | PASS (test commit `b5f0ec1` before behavior `2d31748`) | `test/core/shard_test.dart` |
| `lib/src/reports/create_report.dart` | PASS (same pairing) | `test/reports/create_report_test.dart` |
| `lib/src/reports/json_report.dart` | PASS (same pairing) | `test/reports/json_report_test.dart` |
| `lib/src/core/core.dart` | test-after waiver | covered by `test/reports/json_report_test.dart` + `test/reports/create_report_test.dart` |
| `lib/src/mutation_test.dart` | test-after waiver | covered by `test/core/mutation_test_shard_test.dart` + `test/bin/cli_shard_test.dart` |
| `lib/src/reports/report_formats.dart` | test-after waiver | covered by `test/reports/json_report_test.dart` + `test/reports/create_report_test.dart` |
| `lib/src/reports/xunit_report.dart` | test-after waiver | covered by `test/reports/deterministic_report_test.dart` |

The 4 waived files are wiring/enumeration touches (barrel export, enum
member, named parameter, constructor fields) whose behavior tests live in
suites named after the *consuming* module. The auditor pairs strictly by
basename, so those suites cannot satisfy its pairing; the behaviors
themselves are test-first (test commit `b5f0ec1` precedes every behavior
commit).

**test-after waiver**: `lib/src/core/core.dart`,
`lib/src/mutation_test.dart`, `lib/src/reports/report_formats.dart`,
`lib/src/reports/xunit_report.dart` — behavior tests exist and are
test-first under paired suite names (see table); only the auditor's strict
filename pairing cannot see them. Waived per fleet rule with dated line
2026-12-20.

## Suite

`dart test -j 2` on the final tree: **205 passing**, 1 failing —
`test/reports/report_data_test.dart: no data write command line report`, the
pre-existing `Elapsed: 0:00:00` timing flake (reproduces on the clean tree
via `git stash`; not caused by this feature).

Analyzer: `dart analyze` → No issues found.
