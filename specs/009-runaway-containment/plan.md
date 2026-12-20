# Implementation Plan: Runaway Process Containment

**Branch**: `feat/issue-45` | **Spec**: [spec.md](./spec.md)

## Summary

Add two opt-in per-command bounds beside the existing `timeout`: a memory cap on the command's process tree and a per-test stall limit driven by the dart test JSON events. Both reuse the existing `killProcessTree` escalation and report `TestResult.Timeout`.

## Technical Context

- Dart 3.14 package `zuraffa_mutation_test`; no new dependencies.
- Process spawning is centralized in `TestRunner._start` (`lib/src/core/test_runner.dart`), so one watchdog serves classic, schemata and parallel runs.
- Platform process helpers live on the `SystemInteractions` seam (`lib/src/core/system_interactions.dart`), which the unit tests subclass.
- XML `<command>` attributes are parsed in `Configuration._addCommand` (`lib/src/configuration/configuration.dart`) and documented in the `-s` example (`lib/src/configuration/builtin_rules.dart`).

## Design

### Memory cap (`max-memory-mb`)

- `Command.maxMemoryMb` (int?, megabytes).
- `SystemInteractions.processTreeRssKb(pid)` sums `ps -ax -o pid=,ppid=,rss=` over the pid's descendants (same BFS as the kill helpers); `null` when the table cannot be read.
- In `_start`, a 500 ms `Timer.periodic` samples the tree while the cap is configured; the first sample over the cap triggers the shared kill future and marks the run.

### Per-test stall limit (`test-stall-timeout`)

- `Command.testStallTimeout` (Duration?).
- `TestEventMonitor` records `testStart` ids with their clock time and removes them on `testDone`/`done`; `oldestRunningTestStart` exposes the minimum. The clock is injectable.
- The monitor is created when the stall limit is set even without fail-fast; the early-kill-on-failure behavior still requires the JSON monitor mode, so a stall-only configuration changes no existing behavior.
- A 1 s watchdog compares the oldest running test's age with the limit and triggers the shared kill.

### Shared kill and reap

- One `Future<void>?` per run; abort (`kill()`), early termination, timeout, memory and stall all await/trigger it.
- After a limit kill the runner awaits `process.exitCode` with a 5 s bound.

## Files

| File | Change |
|---|---|
| `lib/src/core/commands.dart` | `maxMemoryMb`, `testStallTimeout`, copy + json-reporter argument |
| `lib/src/core/system_interactions.dart` | `processTreeRssKb`, `parseProcessTable` |
| `lib/src/core/test_events.dart` | running-test tracking with an injectable clock |
| `lib/src/core/test_runner.dart` | watchdogs, shared kill future, bounded reap |
| `lib/src/configuration/configuration.dart` | attribute parsing |
| `lib/src/configuration/builtin_rules.dart` | `-s` documentation |
| `test/**` | unit + real-process fixtures |

## Verification

- Slice: `dart format` on touched paths, `dart analyze` on touched paths, `dart test -j 2` on the touched test files.
- Full suite once before the PR: `dart test -j 2`.
