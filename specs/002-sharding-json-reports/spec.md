# Feature Specification: Mutant-level sharding, structured JSON reports, and deterministic output

**Feature Branch**: `002-sharding-json-reports`

**Created**: 2026-12-20

**Status**: Draft

**Input**: User description: "Mutant-level native sharding (--shard i/n), structured JSON/NDJSON reports (-f json), and deterministic report mode. Tracked as issue arrrrny/zuraffa_mutation_test#10."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Shard mutants across CI jobs (Priority: P1)

A CI operator with a slow mutation gate splits the mutant run across N
parallel CI jobs by passing `--shard <i>/<n>` (1-indexed). Each job receives
a deterministic, disjoint slice of the discovered mutants, so even a single
hot file with 200 mutants splits evenly instead of leaving one straggler
shard. An aggregator can verify the union of all shards covers every mutant
exactly once.

**Why this priority**: This is the gap that forces file-level workarounds
today; it unlocks the parallel speedup downstream gates depend on.

**Independent Test**: Given a fixed mutant population, run every shard
`1/n..n/n` and assert the union equals the unsharded set with no duplicates
and balanced sizes (`ceil(M/n)`/`floor(M/n)`).

### User Story 2 - Machine-readable JSON report (Priority: P1)

A quality-gate maintainer consumes `mutation-test-report.json` (written by
`-f json` and included in `-f all`). The schema is versioned and explicitly
lists every scoped file — including files with 0 mutations — plus structured
per-mutant records, so the gate no longer scrapes HTML or xUnit free-text.

**Why this priority**: Removes the fragile HTML-scraping workaround in
downstream gates and makes zero-mutant files verifiable.

**Independent Test**: Generate the report for a config with a 0-mutant file;
parse with a JSON decoder; assert the file appears with its counts and the
schema version is present.

### User Story 3 - Deterministic reproducible reports (Priority: P2)

A release engineer compares report artifacts from two runs of the same
input. With `--deterministic`, the JSON/xUnit/JUnit reports are
byte-identical: no wall-clock timestamps, no hostname, elapsed times
zeroed/normalized, canonical ordering.

**Why this priority**: Valuable for caching/reproducibility, but not
required for the sharding and gate-consumption workflows.

**Independent Test**: Run the same input twice with `--deterministic`;
assert the report files are byte-identical.

### Edge Cases

- `--shard` with a malformed spec (missing `/`, non-numeric parts, `0/2`,
  `3/2`) exits with the usage/config error code and a clear message.
- `--shard 1/1` behaves exactly like no shard flag.
- A shard whose slice is empty (more shards than mutants) completes
  successfully with an empty report that still carries shard metadata.
- `-f json` combined with `-f all` writes the JSON report alongside the
  other formats without changing their content.
- `--deterministic` must not alter which mutants run — only how results are
  rendered.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-1**: The CLI accepts `--shard <index>/<total>` where index and total
  are integers with `1 <= index <= total`; malformed or out-of-range specs
  fail with the documented usage/config error code.
- **FR-2**: The mutant population is partitioned deterministically across
  `total` shards: the ordered mutant list is split into balanced slices
  (sizes differ by at most 1); shard `i` runs only its slice.
- **FR-3**: Shard partitions are disjoint and their union over
  `1/total..total/total` equals the full unsharded mutant set.
- **FR-4**: Reports carry shard metadata (index, total, mutants in this
  shard, total mutants in scope).
- **FR-5**: `ReportFormat` gains a `json` selection; `-f json` writes
  `mutation-test-report.json` into the output directory; `-f all` includes
  it.
- **FR-6**: The JSON report follows a versioned schema: schema version, tool
  version, shard metadata, per-file entries for EVERY scoped file (including
  0-mutant files) with counts by status, and per-mutant entries (file, line,
  rule, status, mutated text, elapsed time).
- **FR-7**: `--deterministic` normalizes all volatile fields (timestamps,
  hostname, elapsed times) and produces byte-identical report files across
  repeated runs on identical inputs for the json, xunit and junit formats.
- **FR-8**: Without the new flags, existing formats and runs are unchanged
  (backward compatible).

### Key Entities

- **Shard selection**: index/total pair, validated at option parsing.
- **Mutant slice**: the deterministic sub-list of the ordered mutant plan
  assigned to one shard.
- **JSON report document**: versioned schema instance carrying summary,
  files (complete list), mutants, shard metadata.

### Assumptions

- The mutant ordering is the engine's existing deterministic discovery order
  (rules in config order, matches in text order); no new ordering is
  introduced.
- "Deterministic" covers the report artifacts; the console progress bar
  remains live.
- Sharding partitions the mutants to run; file selection (which files are
  scanned) stays global, so every shard can compute the same plan.

### Dependencies

- The deterministic directory listing and sorted report data landed in the
  correctness PR (#14).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- Union of shards `1/4..4/4` over a fixed input equals the unsharded mutant
  set exactly (no duplicates, none missing); each shard size is within 1 of
  `M/4`.
- A JSON report for a config containing a 0-mutant file lists that file with
  its zero counts and parses with a standard JSON decoder.
- Two consecutive `--deterministic` runs on identical inputs produce
  byte-identical json/xunit/junit artifacts.
- Omitting the new flags leaves report bytes and exit behavior unchanged
  versus the previous release on the same inputs (backward compatibility).
