# Feature: LineIndex consumers + count() benchmark parity

**Issue**: arrrrny/zuraffa_mutation_test#29 (acceptance follow-up for PR #24)

## Gaps named by #29

1. `LineIndex` was parity-tested but only consumed for `LineRange` intervals;
   the per-mutant line lookup still called `findLineFromPosition` from
   offset 0 (`createMutatedLine` via `MutationIterator`).
2. The benchmark tested `FileMutationIndex` build+query with a 5s threshold;
   it did not exercise `count()` nor assert parity with naive matching.

## Solution

1. `createMutatedLine` takes an optional `lineIndex`; all line lookups
   (start line, line start, line end, end line) go through the index
   (`O(log L)`). `MutationIterator` builds one `LineIndex` per text
   (reusing `index.lineIndex` when a `FileMutationIndex` is supplied), so no
   per-mutant full-text scan remains. The mutated-text end-of-line lookup
   keeps the `O(line)` `indexOf` helper (a per-mutant `LineIndex(mutated)`
   build was measured at 37s for 5k mutants and reverted).
2. `count()` no longer materializes mutated texts: `_countMutations` uses
   the new `countMutationsFor` (shared zero-width skip + position checks,
   one mutant per accepted match per replacement). Measured on 5,000 lines
   with 25 regex exclusions: 37s -> ~0.7s steady state (pattern scanning
   itself is ~0.65s on the loaded host).
3. The 4th `allMutations` call site (`_materializeMutations`) now passes
   the precomputed `FileMutationIndex` like the other three.

## Acceptance criteria

- [x] Per-mutant line lookup uses the precomputed newline-offset index.
- [x] `count()` benchmark: 5,000+ lines, 25 `<exclude><regex>` rules,
      well under 1s (warmup pass excluded from the measurement), with
      exact parity against the naive per-position scan.
