# Workaround: `dry-exit-code`

- **Issue**: https://github.com/arrrrny/zuraffa_mutation_test/issues/91
- **Source**: `EXAMPLE_PLAN.md` (`REQ-11: mutation_test CLI Subprocess`)
- **Discovered at**: `zuraffa_mutation_test@2.0.7` (`99c80be`)

## Why (Misfire + Root Cause)

In `lib/src/mutation_test/execution.dart:218`, dry runs return `TestReport(TestResult.Undetected)` for every planned mutant. When a dry census finds one or more mutations, `ReportData.detectedFraction` is `0.0` and `ReportData.success` is `false` (`test/full_test.dart:51` explicitly expects `foundAll == false` for the library API).

`bin/mutation_test.dart:412-415` exits `1` whenever `!foundAll`, without exempting `--dry` runs. As a result, `mutation_test -d example/config.xml` (98 mutations) exits `1` instead of `0`.

## What (Isolated Workaround)

- File: `example/bin/zuraffa_mutation_test_example.dart`
  - In `_runReq11()`, accept exit code `1` for `--dry` runs when stdout reports `Planned <N> mutations!` with `N > 0` and verify source bytes remain untouched.
  - No files under `lib/` or `bin/` were modified.

## Proper Implementation Plan

1. Exempt `--dry` runs from the `!foundAll` exit-`1` branch in `bin/mutation_test.dart:412-415` (so CLI dry census exits `0` regardless of mutation count).
2. Add a CLI regression test in `test/bin/` running `--dry` over a fixture with > 0 mutations and asserting exit code `0`.

## Exit Criteria

- `arrrrny/zuraffa_mutation_test#91` is resolved and merged.
- `_runReq11()` asserts strict exit code `0` for `--dry` runs and the workaround comment/log line are removed.
