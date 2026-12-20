// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';

class MockTestRunner extends TestRunner {
  int killCallCount = 0;
  bool rvKill = false;

  @override
  bool kill() {
    killCallCount++;
    return rvKill;
  }

  int runCallCount = 0;
  List<Map<String, String>?> environments = [];

  /// The per-test targets of every run call, in call order (null = the
  /// file-level suite).
  List<List<String>?> targetsCalls = [];

  /// Scripted answers, consumed in order. An entry is either a
  /// [TestReport] to return or an error to throw. Falls back to [rvReport].
  List<Object> scripted = [];
  TestReport rvReport = TestReport(TestResult.Detected);

  @override
  Future<TestReport> run(
    Configuration config,
    SystemInteractions system, {
    bool outputOnFailure = false,
    Map<String, String>? environment,
    bool Function(Command)? include,
    bool allowEarlyKill = true,
    String? targetFile,
    List<String>? testTargets,
  }) async {
    runCallCount++;
    environments.add(environment);
    targetsCalls.add(testTargets);
    if (scripted.isNotEmpty) {
      final next = scripted.removeAt(0);
      if (next is TestReport) {
        return next;
      }
      throw next;
    }
    return rvReport;
  }

  void clear() {
    killCallCount = 0;
    runCallCount = 0;
    environments.clear();
    targetsCalls.clear();
    scripted.clear();
  }
}
