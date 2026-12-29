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
    show Command, TestReport, TestResult, TestSelection, UntestedPolicy;
export 'package:zuraffa_mutation_test/src/reports/report_formats.dart';
export 'package:zuraffa_mutation_test/src/configuration/builtin_rules.dart';
export 'package:zuraffa_mutation_test/src/version.dart';
export 'package:zuraffa_mutation_test/src/create_license_text.dart';
export 'package:zuraffa_mutation_test/src/configuration/configuration.dart'
    show Configuration, TargetFile;
export 'package:zuraffa_mutation_test/src/configuration/coverage.dart'
    show FileCoverage, ProjectLineCoverage;
export 'package:zuraffa_mutation_test/src/configuration/per_test_coverage.dart'
    show PerTestCoverageIndex, TestTarget;
export 'package:zuraffa_mutation_test/src/core/app_progress_bar.dart'
    show AppProgressBar;
export 'package:zuraffa_mutation_test/src/core/errors.dart' show MutationError;
export 'package:zuraffa_mutation_test/src/core/mutant_plan.dart'
    show MutantDescriptor, MutantPlan;
export 'package:zuraffa_mutation_test/src/core/mutated_line.dart'
    show MutatedLine;
export 'package:zuraffa_mutation_test/src/core/mutation.dart' show Mutation;
export 'package:zuraffa_mutation_test/src/core/platform_factory.dart'
    show PlatformFactory;
export 'package:zuraffa_mutation_test/src/core/shard.dart' show Shard;
export 'package:zuraffa_mutation_test/src/core/system_interactions.dart'
    show SystemInteractions;
export 'package:zuraffa_mutation_test/src/core/test_runner.dart'
    show TestRunner;
export 'package:zuraffa_mutation_test/src/reports/file_mutation_results.dart'
    show FileMutationResults;
export 'package:zuraffa_mutation_test/src/reports/ratings.dart' show Ratings;
export 'package:zuraffa_mutation_test/src/reports/report_data.dart'
    show ReportData;
