# Tasks: Mutant-level sharding, structured JSON reports, deterministic output

**Feature**: 002-sharding-json-reports
**Generated**: 2026-12-20

## Phase 1 — Shard selection (User Story 1)

- [ ] T1 (behavior) Shard.parse accepts `1/4` and rejects `0/4`, `3/2`, `1`, `a/b`, `1/0` with MutationError [spec: FR-1]
- [ ] T2 (behavior) Partition of M=10 over 4 shards yields sizes 3,3,2,2 — disjoint, union complete [spec: FR-2, FR-3]
- [ ] T3 (behavior) Shard(1,1) runs the full set; a shard beyond the mutant count runs an empty slice without error [spec: FR-2]
- [ ] T4 (behavior) A sharded run only executes its slice: with the tiny gate fixture, shard 1/2 runs the first half and shard 2/2 the second; union of results covers all mutants [spec: FR-2, FR-3]
- [ ] T5 (wiring) `MutationTest` accepts an optional `shard`; `--shard i/n` parsed in bin; malformed spec exits 2 [spec: FR-1]

## Phase 2 — JSON report (User Story 2)

- [ ] T6 (behavior) `ReportFormat.json` exists; `-f json` writes `mutation-test-report.json` parseable by `dart:convert` [spec: FR-5]
- [ ] T7 (behavior) JSON includes `schemaVersion` and tool version; summary carries total/detected/undetected/timeout/notCovered/killRate [spec: FR-6]
- [ ] T8 (behavior) A 0-mutant file appears in `files` with zero counts [spec: FR-6]
- [ ] T9 (behavior) Per-mutant entries carry id, file, line, ruleId, replacementIndex, original, mutated, status, elapsedMs — in deterministic order [spec: FR-6]
- [ ] T10 (behavior) Shard metadata present in JSON when a shard is set, absent/null otherwise [spec: FR-4]
- [ ] T11 (wiring) `-f all` includes the JSON report alongside the others [spec: FR-5]

## Phase 3 — Deterministic mode (User Story 3)

- [ ] T12 (behavior) xunit/junit under `--deterministic` carry the fixed epoch timestamp and `localhost` hostname [spec: FR-7]
- [ ] T13 (behavior) Two consecutive deterministic JSON runs are byte-identical [spec: FR-7]
- [ ] T14 (behavior) Deterministic mode does not change which mutants run — only rendering [spec: FR-7]
- [ ] T15 (wiring) `--deterministic` parsed in bin and threaded to reporters [spec: FR-7]

## Phase 4 — Non-behavior

- [ ] T16 README: document `--shard`, `-f json`, `--deterministic` [spec: all]
- [ ] T17 Full suite + format + analyze green; `zfa tdd verify` evidence [spec: all]
