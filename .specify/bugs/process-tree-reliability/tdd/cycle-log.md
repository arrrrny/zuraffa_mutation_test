# Cycle Log: Process-tree leaks, crash-safe restoration, SIGTERM, O(N²) output, XML command parsing

Append only. Newest last. Every entry's `red` block is the evidence that the test
existed and failed before the implementation.

## Baseline

- suite: `dart test -j 2` -> 184 passed, 2 failed
- failing (pre-existing, unrelated timing flakes under host load):
  `test/reports/report_data_test.dart` "With data write command line report"
  (`Expected: 'Elapsed: 0:00:00' Actual: 'Elapsed: 0:00:01'`) and
  "no data write command line report" (`0:00:02`)
- commit: `1408e0a`
- recorded: cycle 0, before any change

## Cycle 1: U1–U8 command parsing (expected-return + tokenizer)

- tests: `test/configuration/configuration_test.dart` (new, 8 tests)
- red: `dart test test/configuration/configuration_test.dart`
  -> `+2 -6` (6 failed):
  - U1: `Expected: <1> Actual: <0>` — `expected-return` silently ignored
  - U3: `Expected: throws MutationError Actual: <Closure>` — no conflict check
  - U5: `Actual: ['test', '--name', '"group', 'test"']` — quotes split
  - U6: `Actual: ['run', '--tags', "'a", "b'"]` — quotes split
  - U7: `Actual: ['run', 'path\\', 'with\\', 'space.dart']` — escapes split
  - U8: `Expected: 'dart' Actual: ''` — leading whitespace became empty argv[0]
  (U2/U4 passed pre-fix: `expected` attribute already read; kept as
  backward-compat pins)
- green: `lib/src/configuration/configuration.dart` — `_addCommand` now reads
  `expected-return` with fallback to `expected` (conflicting values throw
  `MutationError`) and tokenizes via the new quote/escape-aware
  `_splitCommandLine` (single quotes, double quotes, backslash escapes,
  whitespace collapsing, no empty args).
  `dart test test/configuration/configuration_test.dart` -> `+8: All tests passed!`
- regression: `dart test test/configuration/parse_xml_test.dart
  test/configuration/infer_commad_test.dart` -> `+21: All tests passed!`
- refactor: tokenizer extracted as a top-level function next to its only
  caller; no behavior change
- commit: see git log (`fix(configuration): honor expected-return and
  quote-aware command tokenization`)

## Cycle 2: U9/U11 bounded output capture

- tests: `test/core/test_runner_test.dart` (new)
- red: `dart test test/core/test_runner_test.dart`
  -> U9 failed: `Expected: a value less than <70000> Actual: <318904>`
  — unbounded O(N²) `stdout += e` accumulation printed 30000 lines in full.
  U11 passed pre-fix and stays as the regression pin for failure printing.
- green: `lib/src/core/test_runner.dart` — `_start` captures stdout/stderr
  through `_BoundedCapture` (StringBuffer append, trimmed to the last 64 KiB).
  Re-run -> `+1: All tests passed!` (U9)
- refactor: `_BoundedCapture` is a private class in test_runner.dart with a
  single write() seam; toString() trims on read
- commit: see git log (`fix(runner): bounded output capture ...`)

## Cycle 3: U13 crash-safe restoration

- tests: `test/mutation_test_test.dart` (new)
- red: `dart test test/mutation_test_test.dart -n "U13"`
  -> `Expected: a value greater than or equal to <2> Actual: <1>` — the
  mutated text was written, then the runner threw, and no restore write
  followed (first fixture attempt threw in validate() with 0 writes — fixed
  the fixture to a minimal XML config with a command so the red is for the
  right reason)
- green: `lib/src/mutation_test.dart` — `_runMutationTest` wraps
  `_doMutationTests` in try/finally; the finally restores the original file
  whenever `!dry`. Re-run -> `+1: All tests passed!`
- refactor: none; the restore moved verbatim into the finally block
- commit: see git log (`fix(mutation-test): restore original file in finally`)

## Cycle 4: U10/U12 process-tree termination with escalation

- tests: `test/core/system_interactions_test.dart` (new),
  `test/core/test_runner_test.dart` (U10)
- red: `dart test test/core/system_interactions_test.dart` -> compile error
  `The method 'killProcessTree' isn't defined for the type
  'SystemInteractions'`; `dart test test/core/test_runner_test.dart`
  -> U10 failed: `Expected: true Actual: <false>` — grandchild `sleep 300`
  still alive after the 2 s timeout kill
- green: `lib/src/core/system_interactions.dart` — new `killProcessTree(pid,
  {grace})`: captures descendants via `ps -ax -o pid=,ppid=` BFS BEFORE any
  signal (descendants reparent when the root dies), SIGTERMs the tree, waits
  the grace period, re-scans `ps`, SIGKILLs survivors; `taskkill /T /F` on
  Windows. `lib/src/core/test_runner.dart` — the timeout path awaits
  `killProcessTree` so the tree is dead when run() returns; `kill()` starts
  the tree kill and `whenKilled()` exposes its completion.
  Re-runs -> `+2` (kill tree) and `+3` (process tests) all passed
- refactor: none
- commit: see git log (`fix(runner): kill the whole process tree ...`)

## Cycle 5: U14/U15 abort await + SIGTERM handling

- tests: `test/mutation_test_test.dart` (U14),
  `test/bin/signal_handling_test.dart` + `test/bin/signal_probe.dart` (new)
- red: U14 -> `the sweep must wait for the kill to complete` (whenKilled
  never awaited); U15 -> compile error `The function 'registerAbortHandlers'
  isn't defined`
- green: `lib/src/mutation_test.dart` — `runMutationTest` awaits
  `_testRunner?.whenKilled()` after the file loop so the SIGKILL escalation
  finishes before the process exits; `bin/mutation_test.dart` — extracted
  `registerAbortHandlers` watching SIGINT and, on POSIX, SIGTERM (both call
  `abortMutationTest`). Re-runs -> all passed
- test-harness lessons recorded: `dart run <script>` wraps the script in a
  child VM (a kill hits the wrapper -> exit 255; spawn `dart <script>`
  directly), and a test that stops reading a child's stdout after the line
  it waited for breaks the pipe when the child prints again; the probe's
  startup under pool load takes >30 s, so the READY wait is 120 s
- commit: see git log (`fix(bin): handle SIGTERM ...`)

## Notes and deviations

- `report_data_test.dart` timing flakes predate this work (baseline reds).
- Branch name is `fix/process-tree-reliability` per the bug extension's
  convention; it was initially created as `fix/issue-8-reliability` and
  renamed before any commit landed.
