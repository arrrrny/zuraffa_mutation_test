/// This library provides functionality to test the quality of your automated tests
/// via mutation testing.
///
/// Especially for software that has to provide functional safety,
/// the tests have to be of high quality and recognize any change in behavior of
/// your code.
/// In order to verify the quality of your tests, create an instance of the "MutationTest"
/// class and call method runMutationTest().
library;

// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

export 'package:zuraffa_mutation_test/src/mutation_test.dart';
export 'package:zuraffa_mutation_test/src/core/ast_mutation.dart';
export 'package:zuraffa_mutation_test/src/core/concurrency.dart';
export 'package:zuraffa_mutation_test/src/core/commands.dart'
    show TestSelection, UntestedPolicy;
export 'package:zuraffa_mutation_test/src/reports/report_formats.dart';
export 'package:zuraffa_mutation_test/src/configuration/builtin_rules.dart';
export 'package:zuraffa_mutation_test/src/version.dart';
export 'package:zuraffa_mutation_test/src/create_license_text.dart';
