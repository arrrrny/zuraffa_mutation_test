# Workaround: `concurrency-error-stdout`

- **Issue**: https://github.com/arrrrny/zuraffa_mutation_test/issues/92
- **Source**: `EXAMPLE_PLAN.md` (`REQ-11: mutation_test CLI Subprocess`)
- **Discovered at**: `zuraffa_mutation_test@2.0.7` (`99c80be`)

## Why (Misfire + Root Cause)

In `bin/mutation_test.dart:327-334`, invalid `--concurrency` handling calls `print(...)` followed by `printUsage(parser, 2)` instead of `handleCommandLineError(parser, ...)`. This writes the diagnostic error message to `stdout` while writing the usage text to `stderr`, violating the documented `diagnostics -> stderr` contract.

## What (Isolated Workaround)

- File: `example/bin/zuraffa_mutation_test_example.dart`
  - In `_runReq11()`, still assert strict `stderr` diagnostics for `--shard 9/2` and `--max-survivors 0`, and check `stdout` for `--concurrency 0` with a loud `[WORKAROUND arrrrny/zuraffa_mutation_test#92]` line.
  - No files under `bin/` or `lib/` were modified.

## Proper Implementation Plan

1. Replace `print(...)` + `printUsage(parser, 2)` at `bin/mutation_test.dart:328-333` with `handleCommandLineError(parser, 'Invalid value for --concurrency: "${argResults[concurrency]}" (expected an integer >= 1 or "auto")')`.
2. Add a CLI regression test asserting invalid `--concurrency` exits `2`, leaves `stdout` empty, and writes the error message to `stderr`.

## Exit Criteria

- `arrrrny/zuraffa_mutation_test#92` is resolved and merged.
- `_runReq11()` asserts `--concurrency 0` writes its error strictly to `stderr` (with empty `stdout`) and the workaround comment/log line are removed.
