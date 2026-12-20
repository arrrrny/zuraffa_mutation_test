# Feature: Precomputed exclusion intervals, line-offset index, single-pass mutant plan

**Feature ID**: 004-precompute-intervals
**Issue**: arrrrny/zuraffa_mutation_test#9
**Priority**: P1

## Problem (verified in the current tree)

1. **`O(M·E·L)` exclusion rescanning** — `RegexRange.isInRange` runs
   `pattern.allMatches(text)` over the *entire file* on every call, and
   `_isPositionOk` calls `_isInRange` twice per candidate match
   (`position.start` and `position.end`) for every exclusion.
2. **`O(L)` line scans from offset 0** — `findLineFromPosition` is called per
   match in `LineRange.isInRange` and `createMutatedLine`, always scanning
   from the file start.
3. **Duplicate config/file parsing in `runMutationTest()`** — `count()`
   parses all XML configurations, reads every target file, runs every rule
   and exclusion scan; then `_runMutationTest()` parses the XML configs a
   second time, re-reads every file, and re-runs every rule/exclusion scan.

## Proposed solution

1. **Per-file `FileMutationIndex`** (new, `lib/src/core/file_mutation_index.dart`):
   - `LineIndex`: sorted newline offsets + `lineAt(offset)`/`lineStart(offset)`/
     `lineEnd(offset)` via binary search (`O(log L)`).
   - For each `Range` in the file's whitelist + exclusions: evaluate once
     against the full text, produce sorted merged `[start, end)` interval
     lists; `positionOk(start, end)` = binary search (`O(log E)` per side).
   - Exact semantics preserved: `TokenRange` (incl. its end-token edge case),
     `LineRange` inclusive lines, `RegexRange` `start <= pos < end`.
2. **Single-pass planning** — `count()` (aliased `plan()`) returns a
   `MutantPlan`: immutable per-file list of `MutantDescriptor`
   `(filePath, ruleIndex, matchStart, matchEnd, replacementIndex, line)`.
   `_runMutationTest()` consumes the plan — zero duplicate reads/parses.
   This `MutantDescriptor` is the foundation for parallel workers (#4),
   sharding (#10), and caching (#6).

## User stories

- **US-1 (fast exclusions)**: dry runs on manifests with many regex
  exclusions complete without per-match full-file rescans.
  - FR-1: per-file interval lists precomputed once, queried by binary search.
  - FR-2: exact existing boundary semantics preserved for all three range kinds.
- **US-2 (fast line lookup)**: line numbers come from the offset index.
  - FR-3: `lineAt`/`lineStart`/`lineEnd` are `O(log L)`, built per file.
- **US-3 (single pass)**: one parse, one read, one scan per invocation.
  - FR-4: `count()` produces the plan; `_runMutationTest` never re-parses or
    re-reads.
  - FR-5: `MutantPlan`/`MutantDescriptor` exported for downstream consumers.

## Out of scope

- Per-test coverage mapping / adaptive ordering (issue #5 Part B).
- Parallel execution (#4), sharding (#10), caching (#6), AST engine (#7).

## Acceptance criteria

See `tdd/test-list.md` (A1–A3 acceptance, U1–U10 unit).
