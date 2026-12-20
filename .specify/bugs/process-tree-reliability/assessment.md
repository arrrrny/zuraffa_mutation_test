# Bug Assessment: Process-tree leaks, crash-safe restoration, SIGTERM, O(N²) output, XML command parsing

- **Slug**: process-tree-reliability
- **Created**: 2026-12-19
- **Source**: https://github.com/arrrrny/zuraffa_mutation_test/issues/8
- **Verdict**: valid — all five claims verified against the live source at master (fc1fd86 + 47674ad)
- **Severity**: high (P0) — corrupts working trees and orphans processes on CI

## Report

The issue reports five reliability/correctness bugs in the mutation engine. Every cited location was re-verified in this clone before fixing:

1. `lib/src/core/test_runner.dart:53` and `:92` — `future.kill(ProcessSignal.sigterm)` / `Process.killPid(_pid, ProcessSignal.sigterm)` signal only the direct child; descendants (`dart`, `frontend_server`, `flutter_tester`) survive. No SIGKILL escalation exists.
2. `lib/src/mutation_test.dart:159` — `system.writeFile(current.path, source)` (restore) runs after `await _doMutationTests(data)` with no `try/finally`; any throw leaves the mutated file on disk.
3. `bin/mutation_test.dart:160` — only `ProcessSignal.sigint.watch()` is registered; `SIGTERM` (default CI/container kill) terminates without cleanup.
4. `lib/src/core/test_runner.dart:37-46` — `stdout += e` / `stderr += e` per stream chunk is O(N²) allocation, paid on every mutant run.
5. `lib/src/configuration/configuration.dart:326,339` — `_addCommand` reads only `element.getAttribute('expected')` while `builtin_rules.dart:54,57,58` (and `mutation-test -s` output) document/use `expected-return="…"`; `original.split(' ')` is quote-blind and produces empty-string args on repeated/leading/trailing spaces.

Verified nuance the issue missed: commit 9cb2d8e added a 2-second drain grace for stdout/stderr after timeout (`test_runner.dart:60-62`). The fix must preserve that behavior.

## Symptom

Long sweeps leak CPU-burning descendant processes on every timeout/abort; a thrown error mid-sweep leaves mutated source files on disk; CI `docker stop`/supervisor SIGTERM kills skip cleanup and restore; mutant runs pay O(N²) allocation for output nobody prints; configs using the documented `expected-return` attribute silently fall back to expecting 0, and quoted command arguments are mis-parsed.

## Reproduction

- (a) Spawn a test command that forks a grandchild (`sh -c 'sleep 30 & wait'` style) with a short timeout; after `TestRunner.run` returns, the grandchild still exists (`kill -0 <pid>` succeeds).
- (b) Make a test command throw between mutation-write and restore (or stub `_doMutationTests` to throw); the source file on disk keeps mutated content.
- (c) `kill -TERM <pid>` of a running sweep terminates it with mutated files left behind.
- (d) Config `<command expected-return="1">` parses `expectedReturnValue == 0`.
- (e) `<command>dart test --name "group test"</command>` produces args `[test, --name, "group, test"]` garbage.

## Suspected Code Paths

- `lib/src/core/test_runner.dart` — `_start` (spawn, timeout kill, output capture), `kill()` (abort path).
- `lib/src/core/system_interactions.dart` — platform seam for process helpers (extend here, fakes override it in tests).
- `lib/src/mutation_test.dart` — `_runMutationTest` (restore), `abortMutationTest`/`_continue` (abort), `_doMutationTests` (per-mutant write).
- `bin/mutation_test.dart` — signal registration.
- `lib/src/configuration/configuration.dart` — `_addCommand`.

## Root Cause Hypothesis

The engine was written for direct-child processes only: it treats "kill the child" as "kill the test", assumes no exceptions between file write and restore, and assumes `SIGINT` is the only termination signal. Output capture grew by string concatenation instead of a buffer. The XML parser reads a different attribute name than the documented one and uses naive whitespace splitting.

## Proposed Remediation

1. **Process-tree kill with escalation**: add `SystemInteractions.killProcessTree(int pid, {Duration grace})`. POSIX: enumerate descendants via `ps -ax -o pid=,ppid=` (portable macOS/Linux), BFS from the target pid, `SIGTERM` all descendants + root; after the grace period re-enumerate survivors and `SIGKILL` them. Windows: `taskkill /PID <pid> /T /F`. Call it from the timeout path in `TestRunner._start` and from `TestRunner.kill()`.
2. **Crash-safe restore**: wrap the mutation section of `_runMutationTest` in `try { ... } finally { if (!dry) system.writeFile(current.path, source); }`.
3. **SIGTERM handling**: in `bin/mutation_test.dart`, also watch `ProcessSignal.sigterm` when `!Platform.isWindows`, triggering the same abort path.
4. **Bounded output capture**: capture stdout/stderr into `StringBuffer`s with a bounded tail (keep last ~64 KiB), preserving the 2s drain grace; final text used only for `outputOnFailure` printing.
5. **Command parsing**: `_addCommand` accepts `expected-return` with fallback to `expected` (conflicting values → `MutationError`); quote-aware tokenizer (`_splitCommandLine`) handling single/double quotes, backslash escapes, and whitespace collapsing; no empty args.

## Risks & Considerations

- `ps`-based descendant discovery needs `ps` on PATH (always present on macOS/Linux); Windows uses `taskkill`, which ships with the OS.
- SIGKILL escalation must not fire before the grace period — existing tests that kill fast-exiting processes must stay green.
- The restore `finally` must keep the abort (`_continue == false`) break behavior identical.
- `expected` fallback keeps backward compatibility with existing user configs.

## Open Questions

- None blocking; all decisions resolved in the remediation above.
