# Tasks: Runaway Process Containment

- [ ] T001 Red: configuration tests for `max-memory-mb` and `test-stall-timeout` (valid, invalid, conflicting-free defaults)
- [ ] T002 Red: `parseProcessTable` mapping and malformed-line skipping
- [ ] T003 Red: `TestEventMonitor.oldestRunningTestStart` with an injected clock
- [ ] T004 Red: `resolvedArguments` appends `--reporter json` for a stall-limited dart test command
- [ ] T005 Red: real-process memory-cap test (fixture allocates past a small cap; run reports Timeout; pid gone)
- [ ] T006 Red: real-process stall test (fixture starts a test and hangs; run reports Timeout; pid gone)
- [ ] T007 Green: `Command` fields, copy, reporter argument
- [ ] T008 Green: `SystemInteractions.processTreeRssKb` + parser
- [ ] T009 Green: `TestEventMonitor` running-test tracking
- [ ] T010 Green: `TestRunner._start` watchdogs, shared kill future, bounded reap
- [ ] T011 Green: `Configuration._addCommand` parsing + `-s` documentation
- [ ] T012 Slice gate: format, analyze, touched tests
- [ ] T013 Full suite once, then push and open the PR
