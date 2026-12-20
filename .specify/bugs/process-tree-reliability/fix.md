# Bug Fix: Process-tree leaks, crash-safe restoration, SIGTERM, O(N²) output, XML command parsing

- **Slug**: process-tree-reliability
- **Fixed**: 2026-12-19
- **Assessment**: ./assessment.md
- **Status**: applied
- **TDD artifacts**: ./tdd/test-list.md, ./tdd/cycle-log.md (verification pending via `zfa tdd verify`)

## Summary

Five reliability bugs from issue #8 are fixed test-first: process trees are now
terminated on timeout and abort (SIGTERM with SIGKILL escalation, descendants
included), original files are restored in a `finally` block even when a
mutation run throws, SIGTERM aborts the CLI cleanly on POSIX, command output is
captured through a bounded buffer instead of O(N²) concatenation, and the XML
`<command>` parser honors the documented `expected-return` attribute plus
quote-aware argument tokenization.

## Changes

| File | Change | Notes |
|------|--------|-------|
| `lib/src/core/system_interactions.dart` | modified | new `killProcessTree(pid, {grace})`: descendant capture via `ps -ax -o pid=,ppid=` BFS before signalling, SIGTERM → grace → SIGKILL survivors; `taskkill /T /F` on Windows |
| `lib/src/core/test_runner.dart` | modified | timeout path awaits `killProcessTree`; output captured via `_BoundedCapture` (64 KiB tail); `kill()` starts tree kill, `whenKilled()` exposes completion |
| `lib/src/mutation_test.dart` | modified | restore moved into `try/finally` (runs whenever `!dry`); `runMutationTest` awaits `whenKilled()` before returning |
| `bin/mutation_test.dart` | modified | extracted `registerAbortHandlers` watching SIGINT + SIGTERM (POSIX-guarded) |
| `lib/src/configuration/configuration.dart` | modified | `_addCommand` reads `expected-return` (fallback `expected`, conflict throws); new `_splitCommandLine` tokenizer |
| `test/configuration/configuration_test.dart` | added | U1–U8 |
| `test/core/test_runner_test.dart` | added | U9–U11 (real processes, POSIX-skipped on Windows) |
| `test/core/system_interactions_test.dart` | added | U12 (SIGTERM-ignoring tree, escalation) |
| `test/mutation_test_test.dart` | added | U13–U14 |
| `test/bin/signal_handling_test.dart`, `test/bin/signal_probe.dart` | added | U15 end-to-end SIGTERM probe |

## Tests Added or Updated

- `test/configuration/configuration_test.dart::U1..U8` — `expected-return`
  parsing with backward compatibility and conflict detection; quote/escape-
  aware tokenization with whitespace collapsing.
- `test/core/test_runner_test.dart::U9` — printed failure output stays
  under the 64 KiB tail cap while keeping the newest lines.
- `test/core/test_runner_test.dart::U10` — grandchild process dies on
  command timeout.
- `test/core/test_runner_test.dart::U11` — failure output still shows
  captured stdout/stderr.
- `test/core/system_interactions_test.dart::U12` — tree dies even when the root
  ignores SIGTERM (escalation), and a cooperative tree dies with plain SIGTERM.
- `test/mutation_test_test.dart::U13` — original file restored
  when a mutation run throws.
- `test/mutation_test_test.dart::U14` — abort kills the in-flight
  test and the sweep awaits kill completion; file restored on abort.
- `test/bin/signal_handling_test.dart::U15` — subprocess probe proves SIGTERM
  aborts cleanly (exit 0, `ABORTED` reported).

## Local Verification

- `dart test test/configuration/configuration_test.dart` → 8 passed
- `dart test test/core/system_interactions_test.dart test/mutation_test_test.dart` → 4 passed
- `dart test test/core/test_runner_test.dart` → 3 passed
- `dart test test/bin/signal_handling_test.dart` → 1 passed
- `dart test -j 2` (full suite) → see PR checks; baseline was 184 passed + 2
  pre-existing timing flakes (`report_data_test.dart`), untouched by this fix
- `dart analyze` → no issues; `dart format --set-exit-if-changed` → clean

## Deviations from Assessment

- The abort path keeps `TestRunner.kill()`'s public `bool` signature (no API
  break for consumers) and adds `whenKilled()` for awaiting the escalation;
  the assessment's "await" requirement is implemented at the MutationTest
  layer instead.
- Test harness discoveries (recorded in the cycle log): `dart run <script>`
  spawns a child VM so a signal kill hits the wrapper; a test that stops
  reading a child's stdout breaks the pipe when the child prints again; the
  probe's startup under pool load needs a 120 s budget.

## Follow-ups

- `zfa tdd verify` audit before merge (fleet TDD gate evidence).
- Consider a follow-up issue for the pre-existing `report_data_test.dart`
  timing flakes (assert `Elapsed` ranges instead of exact values).
