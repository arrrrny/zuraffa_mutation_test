---
feature: 002-sharding-json-reports
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 3
planned_at: 6a40bc8
updated_at: 6a40bc8
suite_baseline: green
---

# Test List: Mutant-level sharding, structured JSON reports, deterministic output

## Outer loop: acceptance behaviors

| id  | behavior                                                                     | traces     | kind   | state   | test |
| --- | ---------------------------------------------------------------------------- | ---------- | ------ | ------- | ---- |
| A1  | Union of shards 1/4..4/4 equals the unsharded mutant set, no duplicates      | US-1, FR-3 | example | DONE     | committed (a55f35a) |
| A2  | A sharded CLI run executes only its slice (tiny fixture)                     | US-1, FR-2 | example | DONE     | committed (a55f35a) |
| A3  | `-f json` writes a parseable report listing a 0-mutant file                  | US-2, FR-6 | example | DONE     | committed (a55f35a) |
| A4  | Two deterministic runs produce byte-identical json/xunit/junit reports       | US-3, FR-7 | example | DONE     | committed (a55f35a) |
| A5  | Malformed `--shard` spec exits 2 with a clear message                        | US-1, FR-1 | example | DONE     | committed (a55f35a) |

## Inner loop: unit behaviors

### `lib/src/core/shard.dart`

| id  | behavior                                                          | traces     | kind   | state   | test |
| --- | ----------------------------------------------------------------- | ---------- | ------ | ------- | ---- |
| U1  | `Shard.parse('1/4')` yields index 1 total 4                        | FR-1       | example | DONE     | committed (a55f35a) |
| U2  | `Shard.parse` rejects `0/4`, `3/2`, `1/0`, `a/b`, `1`, empty        | FR-1       | example | DONE     | committed (a55f35a) |
| U3  | Partition of M=10 over 4 shards: sizes 3,3,2,2, disjoint, complete | FR-2, FR-3 | example | DONE     | committed (a55f35a) |
| U4  | Partition of M=0 (no mutants) yields empty slices, no crash        | FR-2       | example | DONE     | committed (a55f35a) |
| U5  | Partition of M=3 over 5 shards yields 3 filled + 2 empty slices    | FR-2       | example | DONE     | committed (a55f35a) |
| U6  | Shard(1,1) partition equals the full range                         | FR-2       | example | DONE     | committed (a55f35a) |

### `lib/src/reports/json_report.dart`

| id  | behavior                                                          | traces     | kind   | state   | test |
| --- | ----------------------------------------------------------------- | ---------- | ------ | ------- | ---- |
| U7  | Schema version + tool version present                              | FR-6       | example | DONE     | committed (a55f35a) |
| U8  | Summary counts match the per-file totals; killRate consistent      | FR-6       | example | DONE     | committed (a55f35a) |
| U9  | 0-mutant file listed with zero counts                              | FR-6       | example | DONE     | committed (a55f35a) |
| U10 | Mutant entries carry id/file/line/ruleId/status/elapsedMs ordered  | FR-6       | example | DONE     | committed (a55f35a) |
| U11 | Shard metadata present when set, null otherwise                    | FR-4       | example | DONE     | committed (a55f35a) |

### `lib/src/reports/xunit_report.dart` (deterministic)

| id  | behavior                                                          | traces     | kind   | state   | test |
| --- | ----------------------------------------------------------------- | ---------- | ------ | ------- | ---- |
| U12 | Deterministic xunit/junit: fixed epoch timestamp, localhost host   | FR-7       | example | DONE     | committed (a55f35a) |
| U13 | Non-deterministic xunit keeps live timestamp/hostname              | FR-8       | example | DONE     | committed (a55f35a) |

### `lib/src/mutation_test.dart` (wiring)

| id  | behavior                                                          | traces     | kind   | state   | test |
| --- | ----------------------------------------------------------------- | ---------- | ------ | ------- | ---- |
| U14 | Deterministic JSON: elapsedMs zeroed; byte-identical across runs   | FR-7       | example | DONE     | committed (a55f35a) |
| U15 | `-f all` includes the JSON file                                    | FR-5       | example | DONE     | committed (a55f35a) |

## Invariants and edge cases still to place

- Deterministic mode never changes which mutants run (covered by A2's
  union check with deterministic on).

## Out of scope

- NDJSON streaming (issue asks for JSON; NDJSON deferred unless trivial).
- Mutant cache / resumable sweeps (issue #6's scope).

## Verification commands

- Single test: `dart test {file} -n "{name}"`
- File: `dart test {file}`
- Full suite: `dart test -j 2`
