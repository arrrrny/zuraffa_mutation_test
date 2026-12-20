# Bug Issue: Fix process-tree leaks, crash-safe restoration, SIGTERM, O(N²) output, XML command parsing

- **Slug**: process-tree-reliability
- **Fetched**: 2026-12-19
- **Issue**: 8
- **URL**: https://github.com/arrrrny/zuraffa_mutation_test/issues/8
- **State**: open
- **Severity**: unknown
- **Author**: arrrrny (Ahmet TOK)
- **Labels**: bug

## Body

Code inspection of `mutation_test 1.8.1` reveals five concrete reliability and correctness bugs that affect long-running sweeps and CI automation:

1. **Orphaned child process trees on timeout and abort** (`lib/src/core/test_runner.dart:51` and `:87`):
   - `future.kill(ProcessSignal.sigterm)` and `Process.killPid(_pid, ProcessSignal.sigterm)` only signal the immediate child PID (e.g., the `flutter` shell/tool wrapper), leaving descendant `dart`, `frontend_server`, and `flutter_tester` worker processes alive and burning CPU/RAM.
   - There is no escalation from `SIGTERM` to `SIGKILL` if a hung process ignores `SIGTERM`.
2. **Non-crash-safe original file restoration** (`lib/src/mutation_test.dart:133-147`):
   - `system.writeFile(current.path, source)` is **not** wrapped in a `try { ... } finally { ... }` block. If `_doMutationTests` throws (e.g., process spawn failure, `MutationError`, I/O error), the mutated source file is left corrupted on disk.
3. **`SIGTERM` is unhandled** (`bin/mutation_test.dart:153`):
   - `bin/mutation_test.dart` only registers `ProcessSignal.sigint.watch()`. CI runners, container runtimes, and process supervisors send `SIGTERM`, causing immediate termination without aborting child processes or restoring the mutated source file.
4. **O(N²) unbounded string concatenation in `TestRunner._start`** (`lib/src/core/test_runner.dart:35-42`):
   - `stdout += e; stderr += e;` allocates and copies the entire accumulated output string on every chunk, even when `outputOnFailure` is `false` (which is true for every mutant run!).
5. **XML `<command>` parsing bugs** (`lib/src/configuration/configuration.dart:316-339` vs `lib/src/configuration/builtin_rules.dart:54`):
   - `builtin_rules.dart` (and `mutation-test -s`) documents `expected-return="0"`, but `Configuration._addCommand` reads `element.getAttribute('expected')` — silently ignoring `expected-return` whenever a non-zero exit code is expected!
   - `_addCommand` splits commands via `original.split(' ')`, which breaks quoted arguments (e.g., `--name "my test"`, paths with spaces) and injects empty `''` arguments on consecutive spaces or leading/trailing whitespace.

## Proposed Solution

1. **Process-tree termination**: Kill the child process group / descendant tree on timeout and abort (`SIGTERM`, followed by `SIGKILL` after a short grace period such as 3–5 s on POSIX; `taskkill /T /F` on Windows).
2. **Guaranteed file restoration**: Wrap the per-file mutation execution in `try { ... } finally { if (!dry) system.writeFile(current.path, source); }`.
3. **Handle `SIGTERM`**: Watch both `ProcessSignal.sigint` and `ProcessSignal.sigterm` (guarded for non-Windows platforms) in `bin/mutation_test.dart` to trigger `abortMutationTest()`.
4. **O(N) bounded output capture**: Replace `stdout += e` / `stderr += e` with `StringBuffer`, and avoid buffering (or cap to a bounded tail) when `!outputOnFailure`.
5. **Fix `<command>` attribute & argv parsing**:
   - Accept both `expected-return` and `expected` in `_addCommand` (throwing `MutationError` if both are present with conflicting values, or preferring `expected-return` consistently).
   - Replace `original.split(' ')` with a proper whitespace/quote-aware argument tokenizer (handling single quotes, double quotes, escaped spaces, and trimming leading/trailing/repeated whitespace).

## Acceptance Criteria

- [ ] On command timeout or `abortMutationTest()`, `TestRunner` terminates the entire descendant process tree (not just the direct child PID) with `SIGTERM` followed by `SIGKILL` escalation if processes survive past the grace period.
- [ ] `MutationTest._runMutationTest` restores the original file contents inside a `try / finally` block whenever `dry == false`, so any thrown exception leaves the working tree clean.
- [ ] `bin/mutation_test.dart` handles `SIGTERM` (on POSIX) in addition to `SIGINT`, cleanly aborting running tests and restoring original files before exiting.
- [ ] `TestRunner._start` uses `StringBuffer` (or drains without retaining unbounded memory when `outputOnFailure == false`), eliminating O(N²) string concatenation.
- [ ] `Configuration._addCommand` honors `expected-return` (matching `mutation-test -s` output) while retaining backward compatibility with `expected`.
- [ ] `Configuration._addCommand` parses quoted arguments (`--name "foo bar"`, `--tags 'a b'`) and collapses repeated/leading/trailing whitespace without passing empty string args.
- [ ] Unit tests cover: (a) grandchild process termination on timeout, (b) original file restored when `TestRunner.run` throws an exception, (c) `expected-return="1"` parsed as `expectedReturnValue == 1`, and (d) quoted & extra-whitespace command tokenization.

## Comments

**arrrrny** (2026-12-19): forklift in-flight marker for task 45f0cc57-e1a9-4fc4-860b-6e50bfd7b00a (claim notice only, no extra scope).
