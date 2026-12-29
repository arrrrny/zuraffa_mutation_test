// Contract test: every public type referenced by MutationTest's constructor,
// fields and method signatures must be exported through the public barrels, so
// programmatic consumers never import package:zuraffa_mutation_test/src/...
//
// The main library is imported unprefixed; the compatibility shim is imported
// under a prefix so its re-exports can be compared symbol-by-symbol without
// ambiguous-import errors.
import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';
import 'package:zuraffa_mutation_test/mutation_test.dart' as shim;

/// Every contract type the issue names, in a fixed order so both barrels are
/// compared element by element.
const List<Type> contractTypes = [
  Shard,
  MutationError,
  PlatformFactory,
  SystemInteractions,
  TestRunner,
  Command,
  TestReport,
  TestResult,
  ReportData,
  FileMutationResults,
  MutatedLine,
  Mutation,
  MutantPlan,
  MutantDescriptor,
  Configuration,
  TargetFile,
  ProjectLineCoverage,
  FileCoverage,
  PerTestCoverageIndex,
  TestTarget,
  AppProgressBar,
  Ratings,
];

/// The same 22 contract types reached through the compatibility shim, so the
/// shim barrel's exports are compared against the single canonical list above
/// instead of being restated as a second literal.
const List<Type> shimTypes = [
  shim.Shard,
  shim.MutationError,
  shim.PlatformFactory,
  shim.SystemInteractions,
  shim.TestRunner,
  shim.Command,
  shim.TestReport,
  shim.TestResult,
  shim.ReportData,
  shim.FileMutationResults,
  shim.MutatedLine,
  shim.Mutation,
  shim.MutantPlan,
  shim.MutantDescriptor,
  shim.Configuration,
  shim.TargetFile,
  shim.ProjectLineCoverage,
  shim.FileCoverage,
  shim.PerTestCoverageIndex,
  shim.TestTarget,
  shim.AppProgressBar,
  shim.Ratings,
];

void main() {
  test('main barrel exports every contract type', () {
    expect(contractTypes, hasLength(22));
  });

  test('mutation_test.dart shim re-exports every contract type', () {
    expect(shimTypes, hasLength(22));
  });

  test('both barrels re-export the identical symbols', () {
    expect(shimTypes, equals(contractTypes));
  });

  test('contract types are usable programmatically', () {
    const shard = Shard(1, 2);
    expect(shard.index, 1);
    expect(shard.total, 2);

    final error = MutationError('boom');
    expect(error.cause, 'boom');
    expect(() => throw error, throwsA(isA<MutationError>()));
  });
}
