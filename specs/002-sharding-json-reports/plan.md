# Implementation Plan: Mutant-level sharding, structured JSON reports, deterministic output

**Feature Branch**: `002-sharding-json-reports`
**Feature Dir**: `specs/002-sharding-json-reports`
**Generated**: 2026-12-20
**Source**: [spec.md](./spec.md)

## Summary

Three capabilities ride one data path: the engine's ordered mutant plan. A
shard selector partitions that plan deterministically; a new JSON reporter
serializes the full report state (including 0-mutant files); a
deterministic flag normalizes volatile fields in every machine-readable
report.

## Technical Context

- Pure Dart CLI (`bin/mutation_test.dart`), `args` for option parsing,
  `xml` for the existing report formats, `dart:convert` for JSON.
- Report flow: `MutationTest.createReport(reporter, outputPath, format,
  coverageData)` dispatches by `ReportFormat` to per-format writers in
  `lib/src/reports/`.
- Mutant discovery: `Mutation.allMutations(...)` per rule per file, in
  config order; results accumulate into `ReportData` (rules + per-file
  `FileMutationResults`).

## Design

### 1. Shard selection (`lib/src/core/shard.dart` — new)

```dart
class Shard {
  final int index; // 1-based
  final int total;
  const Shard(this.index, this.total);
  static Shard? parse(String spec); // "i/n" or null; throws MutationError
}
```

- `Shard.parse` accepts `i/n` with `1 <= i <= n` (integers); anything else
  throws `MutationError` → CLI exits 2.
- Partition: given the ordered plan length `M`, shard `i` gets the slice
  `[start, end)` with `start = (i-1) * M ~/ n`, `end = i * M ~/ n` — sizes
  differ by at most 1, disjoint, union complete. `Shard(1,1)` is a no-op.
- Wiring: `MutationTest` gains `shard` (nullable); after `_countMutations`
  computed the per-file counts, the flat ordered list of
  `(TargetFile, replacementIndex, matchIndex)` triples is built once and
  each `_doMutationTests` call skips mutations outside its slice — the
  counts and per-file progress bars reflect the shard.

### 2. JSON reporter (`lib/src/reports/json_report.dart` — new)

```json
{
  "schemaVersion": 1,
  "toolVersion": "…",
  "shard": {"index": i, "total": n, "mutantsInShard": k, "totalInScope": m} | null,
  "summary": {"total": …, "detected": …, "undetected": …, "timeout": …, "notCovered": …, "killRate": …},
  "files": [ {"path": …, "total": …, "detected": …, "undetected": …, "timeout": …, "notCovered": …} ],
  "mutants": [ {"id": …, "file": …, "line": …, "ruleId": …, "replacementIndex": …, "original": …, "mutated": …, "status": …, "elapsedMs": …} ]
}
```

- Every scoped file appears in `files`, including 0-mutant files
  (`ReportData.files` already tracks every added input file).
- Canonical ordering: files sorted by path, mutants in discovery order
  (id ascending). `JsonEncoder.withIndent('  ')` for stable bytes.
- `ReportFormat.json` added to the enum; `createReport` writes it; `-f all`
  includes JSON with the other formats.

### 3. Deterministic mode

- `MutationTest` gains `deterministic` (default false); bin passes
  `--deterministic`.
- xunit/junit: when deterministic, `timestamp` is the fixed epoch
  `1970-01-01T00:00:00` and `hostname` is `localhost`.
- JSON: when deterministic, `elapsedMs` fields are 0.
- Volatile data lives only in these fields; file/mutant ordering is
  already canonical.

## Implementation Order

1. Shard parsing + partition + wiring (pure logic — unit tests first).
2. JSON reporter + format wiring (schema tests first, incl. 0-mutant files).
3. Deterministic normalization (byte-identity tests first).
4. CLI flags + README documentation.
