# Feature: zero-width regex match guard

**Issue**: arrrrny/zuraffa_mutation_test#21

## Problem

`MutationIterator` yields matches of any width. `createMutatedLine` assumes
a non-empty match inside one line: for a zero-width match on a `\n`,
`mutationEnd` can become negative, so `mutated.substring(lineStart,
lineEndMutated)` throws `RangeError`.

## Solution

Skip or clamp zero-width matches so the sweep never crashes and the line
mapping stays valid. Exact boundary behavior:
- a zero-width match on a non-newline position is kept as an empty mutation
  (rule still evaluated);
- a zero-width match at a `\n` is skipped (no mutation produced);
- all non-degenerate matches unchanged.

## Acceptance criteria

Each criterion is pinned by a test in `test/core/mutation_test.dart`
(`zero-width regex matches (#21)`):
- A `RegExp` pattern that produces zero-width matches never makes the sweep
  throw (`a*`, `\\*`, `\b`).
- A zero-width match at a `\n` is skipped (its start is absent from the
  yielded mutations).
- Zero-width matches elsewhere and all non-degenerate matches are kept
  unchanged.
