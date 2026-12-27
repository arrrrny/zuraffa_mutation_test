# Workaround: `baseline-tests-placeholder`

- **Issue**: https://github.com/arrrrny/zuraffa_mutation_test/issues/90
- **Source**: `EXAMPLE_PLAN.md` (`REQ-08: Selection, Policies, Per-Test Coverage & LCOV Filtering`)
- **Discovered at**: `zuraffa_mutation_test@2.0.7` (`99c80be`)

## Why (Misfire + Root Cause)

`MutationTest.runMutationTest()` calls `checkTests(data.configuration, data.test)` (`lib/src/mutation_test.dart:291`), which invokes `TestRunner.run()` with `targetFile: null` and `testTargets: null`.

In `lib/src/core/test_runner.dart:100-115`, `TestSelectionEngine` only rewrites a command when `testTargets != null` or `targetFile != null`. When a command contains the documented `{tests}` placeholder (see `README.md:140` and `lib/src/configuration/builtin_rules.dart:62`), the literal string `{tests}` is passed to the subprocess during the baseline check, causing `checkTests()` to abort with:

```text
Error: Running the test commands failed with unmodified code! Aborting.
```

## What (Isolated Workaround)

- File: `example/bin/zuraffa_mutation_test_example.dart`
  - Inside the temporary fixture's `tool/run_tests.dart`, skip the literal `{tests}` argument on baseline execution (falling back to `['test/calc_test.dart']` when no concrete test files remain).
  - In `_runReq08()`, assert that `req08_skip.log` recorded only the baseline `{tests}` invocation (zero mutant test executions) and that `totalNotCovered == totalMutations`.
  - No files under `lib/` were modified.

## Proper Implementation Plan

1. In `lib/src/core/test_runner.dart` (`TestRunner.run`), when `targetFile == null && testTargets == null && cmd.hasTestsPlaceholder`, expand `{tests}` via `TestSelectionEngine` using discovered/configured test roots (or omit it if no roots exist), mirroring the `UntestedPolicy.fullSuite` fallback in `lib/src/core/test_selection.dart:163-173`.
2. Add regression tests in `test/core/` exercising `TestRunner.run()` and `MutationTest.runMutationTest()` with a command containing `{tests}`.

## Exit Criteria

- `arrrrny/zuraffa_mutation_test#90` is resolved and merged.
- The literal `{tests}` handling and `skipLines` adjustment in `example/bin/zuraffa_mutation_test_example.dart` are removed and `example/` passes cleanly without the workaround.
