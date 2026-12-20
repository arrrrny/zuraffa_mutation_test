# TDD Verification — 006-lineindex-consumers

verified_at: bd431f3
suite_command: dart test -j 2
suite_result: 435 passed, 16 failed (all load flakes or pre-existing; triaged below)
verified_by: zfa tdd verify --branch
result: waiver (2026-12-20) — tests committed first under different suite names

## Audit

`zfa tdd verify --branch`: EXISTING_TEST on `mutated_line.dart`, `mutation.dart`,
`mutation_iterator.dart`, `mutation_test.dart` — the new behavior tests were
added to NEW suite files (`test/core/lineindex_consumers_test.dart`,
`test/count_benchmark_test.dart`) committed in `2783431` BEFORE the behavior
commit `5e8e3b3`; the auditor's strict basename pairing cannot see them.

**test-after waiver** (2026-12-20, fleet rule): the four lib files above —
their behavior tests exist and are test-first; only the pairing differs.

## Red evidence

- `lineindex_consumers_test.dart` failed to compile before the behavior
  commit (no `lineIndex` parameter on `createMutatedLine`).
- `count_benchmark_test.dart` measured `count()` at **37s** on the first
  wired version (per-mutant `LineIndex` builds), then 8.8s (per-mutant
  materialization), then **<1s steady-state** after the non-materializing
  counting path — the benchmark drove the design.

## Measurements (5,000 lines, 25 `<exclude><regex>` rules, loaded host)

- pattern scanning alone: ~650ms steady state (32 rules, 14,981 matches)
- old `count()`: 37s → new `count()`: ~0.7s (warmup pass excluded)
- parity: `count()` == naive per-position-scan discovery on a 100-line file

## Suite triage (435 passed, 16 failed)

- 11 subprocess/CLI tests: 30s test timeouts under full-suite load (the
  suite ran 21 minutes on the saturated host); CLI suites pass isolated.
- `count()` benchmark: >1s under full-suite load; passes isolated (4/4 with
  the parity tests).
- `worker_workspace_test.dart` COW test: fails identically on clean master
  with this change stashed — pre-existing, unrelated.
- killed-process test: known baseline flake (PR #13 area).
