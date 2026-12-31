// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/range.dart';

/// A structure holding the information about the mutation input.
class TargetFile {
  final String path;
  final List<Range> whitelist;
  TargetFile(this.path, List<Range> whitelist)
    : whitelist = List.unmodifiable(whitelist);
}
