// Dedicated compatibility shim check: imports ONLY the legacy
// `package:zuraffa_mutation_test/mutation_test.dart` barrel (never
// `zuraffa_mutation_test.dart`) and exercises all 20 primary symbols plus
// `parseConcurrency`.

import 'package:zuraffa_mutation_test/mutation_test.dart';

/// Snapshot of runtime values produced solely via `mutation_test.dart`.
final class CompatBarrelSnapshot {
  CompatBarrelSnapshot({
    required this.version,
    required this.license,
    required this.thresholds,
    required this.rules,
    required this.fullXml,
    required this.excludeStringsXml,
    required this.defaultConfigXml,
    required this.engineValues,
    required this.selectionValues,
    required this.untestedValues,
    required this.formatValues,
    required this.astRuleIds,
    required this.astMatchCount,
    required this.astMutationCount,
    required this.concurrencyFour,
    required this.mutationTestDry,
  });

  final String version;
  final String license;
  final String thresholds;
  final String rules;
  final String fullXml;
  final String excludeStringsXml;
  final String defaultConfigXml;
  final List<String> engineValues;
  final List<String> selectionValues;
  final List<String> untestedValues;
  final List<String> formatValues;
  final List<String> astRuleIds;
  final int astMatchCount;
  final int astMutationCount;
  final int? concurrencyFour;
  final bool mutationTestDry;
}

/// Exercises every exported symbol of `package:zuraffa_mutation_test/mutation_test.dart`.
CompatBarrelSnapshot runCompatBarrelSmokeCheck() {
  const snippet = '''
int sample(int a, int b) {
  if (a == b) {
    return a + b;
  }
  return a - b;
}
''';
  validateDartSource('compat_sample.dart', snippet);

  final ruleIds = [
    for (final AstRuleDefinition def in astRuleDefinitions) def.id,
  ];
  final pattern = AstPattern(AstRuleIds.arithAdd);
  final matches = pattern.allMatches(snippet).toList();
  final replacer = AstReplacement();
  var validReplacementCount = 0;
  for (final m in matches) {
    final astMatch = m as AstMatch;
    final replaced = replacer.replace(snippet, astMatch);
    if (replaced != snippet) {
      validReplacementCount += 1;
    }
  }
  final astMutations = createAstMutations();

  final mt = MutationTest(
    const [],
    'compat_unused_out',
    false,
    true,
    ReportFormat.NONE,
    quiet: true,
    engine: MutationEngine.ast,
    selectTests: TestSelection.imports,
    untestedPolicy: UntestedPolicy.skip,
  );

  return CompatBarrelSnapshot(
    version: mutationTestVersion(),
    license: createLicenseText(),
    thresholds: builtinThresholds(),
    rules: builtinMutationRules(),
    fullXml: fullXMLFile(),
    excludeStringsXml: dartExcludeStringsConfiguration(),
    defaultConfigXml: dartDefaultConfiguration(),
    engineValues: [for (final v in MutationEngine.values) v.name],
    selectionValues: [for (final v in TestSelection.values) v.name],
    untestedValues: [for (final v in UntestedPolicy.values) v.name],
    formatValues: [for (final v in ReportFormat.values) v.name],
    astRuleIds: ruleIds,
    astMatchCount: validReplacementCount,
    astMutationCount: astMutations.length,
    concurrencyFour: parseConcurrency('4'),
    mutationTestDry: mt.dry,
  );
}
