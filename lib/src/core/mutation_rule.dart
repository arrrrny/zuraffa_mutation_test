// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/errors.dart';
import 'package:zuraffa_mutation_test/src/core/replacements.dart';

const String _backUpIdPrefix = 'NamelessMutationRule';

/// A possible mutation of the source file.
///
/// Each occurrence of the pattern will be replaced by one of the replacements and then the test commands are run
/// to check if the mutation is detected.
class Mutation {
  final String? id;

  /// This mutation was parsed as the xth rule.
  /// Used internally to identify mutation rules.
  final int index;
  final Pattern pattern;
  final List<Replacement> replacements = [];

  Mutation(this.index, this.pattern, {this.id}) {
    if (id != null && id!.contains(_backUpIdPrefix)) {
      throw MutationError(
        'An id for a rule must not contain "$_backUpIdPrefix"! Got: $id',
      );
    }
  }

  String get xUnitId => id != null ? id! : '$_backUpIdPrefix-$index';
}
