// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

/// A lightweight, immutable description of one discovered mutant.
///
/// Discovered once during planning; consumed by test executors without
/// re-parsing configurations or re-reading source files. This is the
/// foundation for parallel workers, native sharding, and incremental caching.
class MutantDescriptor {
  /// The path of the mutated source file.
  final String filePath;

  /// The index of the mutation rule that produced this mutant.
  final int ruleIndex;

  /// The start offset of the mutated code in the original text.
  final int matchStart;

  /// The end offset of the mutated code in the original text.
  final int matchEnd;

  /// The index of the replacement variant used.
  final int replacementIndex;

  /// The 1-based line number of the mutation.
  final int line;

  const MutantDescriptor(
    this.filePath,
    this.ruleIndex,
    this.matchStart,
    this.matchEnd,
    this.replacementIndex,
    this.line,
  );
}

/// The complete, ordered list of mutants for one mutation-test run.
///
/// Produced by a single planning pass (parse XML configs once, read each
/// source file once, run every rule and exclusion scan once). The run phase
/// consumes this plan instead of repeating that work.
class MutantPlan {
  final List<MutantDescriptor> mutants;

  /// The total number of discovered mutants.
  final int totalCount;

  const MutantPlan(this.mutants, this.totalCount);
}
