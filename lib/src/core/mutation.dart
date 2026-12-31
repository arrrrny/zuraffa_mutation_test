// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/file_mutation_index.dart';
import 'package:zuraffa_mutation_test/src/core/mutation_iterator.dart';
import 'package:zuraffa_mutation_test/src/core/mutation_rule.dart';
import 'package:zuraffa_mutation_test/src/core/range.dart';

export 'package:zuraffa_mutation_test/src/core/mutation_iterator.dart';
export 'package:zuraffa_mutation_test/src/core/mutation_rule.dart';
export 'package:zuraffa_mutation_test/src/core/mutated_line.dart';

/// Iterates through [text] and replaces all matches of the pattern with every replacement.
/// Only one match is mutated at a time and replaced with a single replacement.
///
/// When [index] - a [FileMutationIndex] built once for the same [text],
/// [whitelist] and [exclusions] - is given, position checks answer from the
/// precomputed intervals instead of rescanning every range.
extension MutationAllMutations on Mutation {
  IterableMutation allMutations(
    String text,
    List<Range> whitelist,
    List<Range> exclusions, {
    FileMutationIndex? index,
  }) {
    return IterableMutation(
      MutationIterator(this, text, whitelist, exclusions, index: index),
    );
  }
}
