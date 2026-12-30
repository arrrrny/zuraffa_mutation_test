// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:xml/xml.dart' as xml;
import 'package:zuraffa_mutation_test/src/core/ast_mutation.dart';
import 'package:zuraffa_mutation_test/src/core/local_scope_policy.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:zuraffa_mutation_test/src/reports/ratings.dart';
import 'package:zuraffa_mutation_test/src/configuration/path_matcher.dart';

part 'configuration/command_line.dart';
part 'configuration/configuration_class.dart';
part 'configuration/configuration_rules.dart';

/// A structure holding the information about the mutation input.
class TargetFile {
  final String path;
  final List<Range> whitelist;
  TargetFile(this.path, List<Range> whitelist)
    : whitelist = List.unmodifiable(whitelist);
}
