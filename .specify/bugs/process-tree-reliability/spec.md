# Bug Spec: Process-tree leaks, crash-safe restoration, SIGTERM, O(N²) output, XML command parsing

- **Slug**: process-tree-reliability
- **Source**: https://github.com/arrrrny/zuraffa_mutation_test/issues/8
- **Derived from**: ./assessment.md
- **Created**: 2026-12-19

## Required fixed behavior (acceptance criteria)

- **AC-1**: On command timeout or `abortMutationTest()`, `TestRunner` terminates the entire descendant process tree (not just the direct child PID) with SIGTERM followed by SIGKILL escalation if processes survive past the grace period.
- **AC-2**: `MutationTest._runMutationTest` restores the original file contents inside a `try / finally` block whenever `dry == false`, so any thrown exception leaves the working tree clean.
- **AC-3**: `bin/mutation_test.dart` handles SIGTERM (on POSIX) in addition to SIGINT, cleanly aborting running tests and restoring original files before exiting.
- **AC-4**: `TestRunner._start` uses `StringBuffer` (or drains without retaining unbounded memory when `outputOnFailure == false`), eliminating O(N²) string concatenation.
- **AC-5**: `Configuration._addCommand` honors `expected-return` (matching `mutation-test -s` output) while retaining backward compatibility with `expected`.
- **AC-6**: `Configuration._addCommand` parses quoted arguments (`--name "foo bar"`, `--tags 'a b'`) and collapses repeated/leading/trailing whitespace without passing empty string args.
- **AC-7**: Unit tests cover: (a) grandchild process termination on timeout, (b) original file restored when a mutation test run throws, (c) `expected-return="1"` parsed as `expectedReturnValue == 1`, and (d) quoted & extra-whitespace command tokenization.

## Failing-test scenarios (from the assessment reproduction)

- (a) A test command forking a grandchild (`sleep`-style) with a short timeout leaves the grandchild alive after `TestRunner.run` returns.
- (b) A throw between mutation write and restore leaves mutated file content on disk.
- (c) `<command expected-return="1">` parses `expectedReturnValue == 0`.
- (d) `<command>dart test --name "group test"</command>` mis-splits quoted args.
- (e) `SIGTERM` to a running sweep terminates without restoring mutated files.

## Out of scope

- Fail-fast streaming early-kill (issue #1), parallel execution (issue #4), and the other enhancement issues — separate pool tasks.
- Fixing the pre-existing timing flakes in `test/reports/report_data_test.dart` (unrelated to this bug).
