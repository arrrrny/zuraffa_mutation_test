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

See tdd/test-list.md (U1–U4).
