// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:mutation_test/src/core/errors.dart';

/// A 1-based shard selection out of [total] parallel runs.
///
/// Mutants are partitioned deterministically: the ordered plan is split
/// into slices whose sizes differ by at most one, so every shard's load is
/// balanced and the union of all shards is the complete plan.
class Shard {
  /// The 1-based index of this shard (1..total).
  final int index;

  /// The total number of shards.
  final int total;

  const Shard(this.index, this.total)
      : assert(index >= 1),
        assert(total >= 1);

  /// Parses a `--shard` value like `2/8`, or returns null for null input.
  ///
  /// Anything malformed or out of range (`1 <= index <= total`) throws a
  /// [MutationError] so the CLI exits with the usage/config error code.
  static Shard? parse(String? spec) {
    if (spec == null) {
      return null;
    }
    final parts = spec.split('/');
    if (parts.length != 2) {
      throw MutationError(
          '--shard expects "<index>/<total>", got: "$spec"');
    }
    final index = int.tryParse(parts[0]);
    final total = int.tryParse(parts[1]);
    if (index == null || total == null) {
      throw MutationError(
          '--shard expects integer "<index>/<total>", got: "$spec"');
    }
    if (total < 1 || index < 1 || index > total) {
      throw MutationError(
          '--shard requires 1 <= index <= total, got: "$spec"');
    }
    return Shard(index, total);
  }

  /// Start (inclusive) of this shard's slice of an ordered plan of [count]
  /// mutants.
  ///
  /// The first `count % total` shards carry one extra mutant, so sizes
  /// differ by at most one and the tail shards are the smallest.
  int sliceStart(int count) {
    final base = count ~/ total;
    final extra = count % total;
    if (index <= extra) {
      return (index - 1) * (base + 1);
    }
    return extra * (base + 1) + (index - 1 - extra) * base;
  }

  /// End (exclusive) of this shard's slice.
  int sliceEnd(int count) {
    final base = count ~/ total;
    final extra = count % total;
    if (index <= extra) {
      return index * (base + 1);
    }
    return extra * (base + 1) + (index - extra) * base;
  }

  /// The length of this shard's slice of a plan of [count] mutants.
  int sliceLength(int count) => sliceEnd(count) - sliceStart(count);

  /// The `(start, end)` bounds of this shard's slice of the WHOLE plan,
  /// restricted to the [count] mutants starting at global [offset].
  ///
  /// The global plan indexes are `[offset, offset+count)`; the shard's
  /// slice of the global plan is `[sliceStart(plan), sliceEnd(plan))`
  /// where `plan = offset + count`. Returns bounds relative to this
  /// file's local mutation list.
  (int, int) sliceBoundsAt(int count, int offset) {
    final plan = offset + count;
    final globalStart = sliceStart(plan);
    final globalEnd = sliceEnd(plan);
    final localStart = globalStart.clamp(offset, plan) - offset;
    final localEnd = globalEnd.clamp(offset, plan) - offset;
    return (localStart, localEnd);
  }

  /// The `(start, end)` bounds of this shard's slice of [count] mutants.
  (int, int) sliceBounds(int count) =>
      (sliceStart(count), sliceEnd(count));

  @override
  String toString() => '$index/$total';
}
