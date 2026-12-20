# Feature Specification: Runaway Process Containment

**Feature Branch**: `feat/issue-45`

**Created**: 2026-12-21

**Status**: Draft

**Input**: [issue 45](https://github.com/arrrrny/zuraffa_mutation_test/issues/45) — a runaway mutant's `dart test` child survived the sweep kill, reparented to init and grew to multi-GB (host OOM risk).

## Context

A mutation sweep bounds each mutant only by the manifest `<command timeout>`. When a mutant blocks the test isolate in a synchronous loop, `package:test`'s per-test timeout cannot fire (its timer lives in the blocked isolate) and the process keeps growing for the rest of the command timeout. The process-tree kill on timeout already exists (issue #8): the remaining exposure is that nothing bounds memory, and nothing bounds a single test's wall time from outside the test isolate.

## User Scenarios & Testing

### User Story 1 - A runaway mutant is bounded by memory, not only by the command timeout (Priority: P1)

An operator configures a memory cap on a test command. A mutant makes the test process allocate without bound; the runner kills the whole process tree as soon as the combined resident memory of the tree exceeds the cap, instead of letting it grow until the command timeout.

**Why this priority**: multi-GB orphans accumulating over a multi-hour sweep is what makes a shared host unreachable.

**Independent Test**: run a fixture command that allocates far more than a small configured cap; the run returns `Timeout` and the fixture process is gone.

**Acceptance Scenarios**:

1. **Given** `<command max-memory-mb="128">`, **When** the process tree's combined RSS exceeds 128 MB, **Then** the tree is killed with SIGTERM and SIGKILL escalation and the run is reported as `Timeout` with a diagnostic line.
2. **Given** no `max-memory-mb` attribute, **When** a command runs, **Then** no memory sampling happens and behavior is unchanged.

### User Story 2 - A blocked single test cannot outlive its wall limit (Priority: P1)

An operator configures a per-test stall limit. One test starts and never finishes because its isolate is blocked; the parent process, which is not blocked, observes that the test has been running past the limit and kills the tree.

**Why this priority**: this is the one timeout that a blocked event loop cannot defeat.

**Independent Test**: run a fixture that emits a `testStart` event and then hangs; with a short stall limit the run returns `Timeout` and the fixture is gone.

**Acceptance Scenarios**:

1. **Given** `<command test-stall-timeout="60">` on a dart/flutter test command with no configured reporter, **When** the command starts, **Then** it runs with `--reporter json` so test events are observable.
2. **Given** a running test that started more than the stall limit ago, **When** the watchdog ticks, **Then** the whole tree is killed and the run is reported as `Timeout`.
3. **Given** tests that start and finish within the limit, **When** the command runs, **Then** it is never killed by the stall watchdog.

### User Story 3 - A limit kill leaves nothing behind (Priority: P2)

After any timeout, memory or stall kill, the runner waits (bounded) for the child to exit before it returns, and every kill path of one run shares one kill future so a pid is never re-signalled after it could have been recycled.

**Independent Test**: after a capped run returns, the recorded fixture pid is not alive.

### Edge Cases

- The process table cannot be read (`ps` missing): memory sampling is inert, the run continues under its command timeout.
- A non dart/flutter command with `test-stall-timeout`: it is honored only if the command itself emits the dart test JSON protocol; no reporter flag is appended.
- A command that exits between two samples: the watchdog signals nothing and the run keeps its real exit code.
- Both the command timeout and a cap fire: the run is reported once, as `Timeout`.

## Requirements

- **FR-001**: `<command max-memory-mb="N">` accepts a positive integer; invalid values are a `MutationError`.
- **FR-002**: While a capped command runs, the combined RSS (KiB) of the command's process tree is sampled at a fixed interval; when it exceeds the cap the shared tree kill starts.
- **FR-003**: `<command test-stall-timeout="S">` accepts a positive integer number of seconds; invalid values are a `MutationError`.
- **FR-004**: When a stall limit is set and the command is a dart/flutter test command without a configured reporter, `--reporter json` is appended.
- **FR-005**: The JSON event monitor tracks the start time of every running test; the oldest running test decides the stall verdict. The clock is injectable for tests.
- **FR-006**: Both attributes are copied by `Command.copyWithArguments`.
- **FR-007**: A run killed by a cap reports `TestResult.Timeout`, never `Detected`.
- **FR-008**: Every kill path of one command run shares one `Future` (no double signalling).
- **FR-009**: After a limit kill, the runner awaits the child's exit for at most five seconds before returning.
- **FR-010**: Both attributes are off by default and documented in the `-s` example XML.

## Key Entities

- `Command` — carries `maxMemoryMb` and `testStallTimeout` beside the existing `timeout`.
- `SystemInteractions.processTreeRssKb` — the platform seam that measures the tree's resident memory.
- `TestEventMonitor` — tracks running tests and their start times from the dart test JSON events.

## Success Criteria

- **SC-001**: A fixture allocating ~256 MB with a 128 MB cap is killed in under 15 s and leaves no process behind.
- **SC-002**: A fixture that starts a test and never finishes it is killed within a few seconds of a 1 s stall limit.
- **SC-003**: The existing suite keeps passing with both attributes absent.
