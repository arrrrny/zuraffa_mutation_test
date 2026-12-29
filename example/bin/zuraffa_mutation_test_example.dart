// Self-verifying runnable example for zuraffa_mutation_test.
// Exercises REQ-01..REQ-12 from ../EXAMPLE_PLAN.md offline and deterministically.

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';
import 'package:zuraffa_mutation_test/mutation_test.dart' as compat;
import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart' as primary;

import 'compat_barrel_check.dart';

final class _AssertionFailure implements Exception {
  _AssertionFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

void _check(bool condition, String message) {
  if (!condition) {
    throw _AssertionFailure(message);
  }
}

void _pass(String reqId, String title) {
  stdout.writeln('[PASS] $reqId: $title');
}

String _readPubspecVersion() {
  final pubspecFile = File(p.join('..', 'pubspec.yaml'));
  final content = pubspecFile.readAsStringSync();
  final match = RegExp(
    r'^version:\s*(\S+)\s*$',
    multiLine: true,
  ).firstMatch(content);
  if (match == null) {
    throw _AssertionFailure('Could not read version from ${pubspecFile.path}');
  }
  return match.group(1)!;
}

Future<void> _runReq01() async {
  final pubspecVersion = _readPubspecVersion();
  final primaryVersion = primary.mutationTestVersion();
  final compatVersion = compat.mutationTestVersion();
  _check(
    primaryVersion.contains(pubspecVersion),
    'Expected mutationTestVersion() to contain "$pubspecVersion", got "$primaryVersion"',
  );
  _check(
    primaryVersion == compatVersion,
    'Primary and compat mutationTestVersion() differ: "$primaryVersion" vs "$compatVersion"',
  );

  final primaryLicense = primary.createLicenseText();
  final compatLicense = compat.createLicenseText();
  _check(primaryLicense.isNotEmpty, 'createLicenseText() returned empty text');
  _check(
    primaryLicense == compatLicense,
    'Primary and compat createLicenseText() differ',
  );
  _check(
    primaryLicense.contains(
          'Redistribution and use in source and binary forms',
        ) &&
        primaryLicense.contains(
          'Neither the name of the copyright holder nor the names of its',
        ),
    'Expected createLicenseText() to contain BSD-3-Clause license text',
  );

  _check(primary.parseConcurrency(null) == 1, 'parseConcurrency(null) != 1');
  _check(primary.parseConcurrency('1') == 1, 'parseConcurrency("1") != 1');
  _check(primary.parseConcurrency('4') == 4, 'parseConcurrency("4") != 4');
  final autoValue = primary.parseConcurrency('auto');
  _check(
    autoValue != null && autoValue >= 1,
    'parseConcurrency("auto") expected >= 1, got $autoValue',
  );
  _check(
    primary.parseConcurrency('0') == null,
    'parseConcurrency("0") expected null',
  );
  _check(
    primary.parseConcurrency('-2') == null,
    'parseConcurrency("-2") expected null',
  );
  _check(
    primary.parseConcurrency('invalid') == null,
    'parseConcurrency("invalid") expected null',
  );
  _check(
    compat.parseConcurrency('4') == 4,
    'compat.parseConcurrency("4") != 4',
  );

  _pass('REQ-01', 'Version, License & Dual-Barrel Parity');
}

Future<void> _runReq02() async {
  final thresholds = primary.builtinThresholds();
  final rules = primary.builtinMutationRules();
  final full = primary.fullXMLFile();
  final excludeStrings = primary.dartExcludeStringsConfiguration();
  final dartDefault = primary.dartDefaultConfiguration();

  final docs = <String, String>{
    'builtinThresholds': thresholds,
    'builtinMutationRules': rules,
    'fullXMLFile': full,
    'dartExcludeStringsConfiguration': excludeStrings,
    'dartDefaultConfiguration': dartDefault,
  };

  for (final entry in docs.entries) {
    _check(entry.value.trim().isNotEmpty, '${entry.key}() returned empty XML');
    XmlDocument.parse(entry.value);
  }

  final thresholdsDoc = XmlDocument.parse(thresholds);
  final thresholdEl = thresholdsDoc.findAllElements('threshold').singleOrNull;
  _check(thresholdEl != null, 'builtinThresholds() missing <threshold>');
  _check(
    thresholdEl!.getAttribute('failure') != null,
    'builtinThresholds() missing failure attribute',
  );
  final ratingNames = thresholdEl
      .findElements('rating')
      .map((e) => e.getAttribute('name'))
      .toSet();
  _check(
    ratingNames.containsAll(const {'A', 'B', 'C', 'D', 'E', 'F'}),
    'builtinThresholds() missing A-F ratings: $ratingNames',
  );

  final rulesDoc = XmlDocument.parse(rules);
  final rulesEl = rulesDoc.findAllElements('rules').singleOrNull;
  _check(rulesEl != null, 'builtinMutationRules() missing <rules>');
  _check(
    rulesEl!.findElements('literal').isNotEmpty &&
        rulesEl.findElements('regex').isNotEmpty,
    'builtinMutationRules() must contain both <literal> and <regex> rules',
  );

  final excludeDoc = XmlDocument.parse(excludeStrings);
  final defaultDoc = XmlDocument.parse(dartDefault);
  final excludeRegexCount = excludeDoc
      .findAllElements('exclude')
      .expand((e) => e.findElements('regex'))
      .length;
  final defaultExcludeRegexCount = defaultDoc
      .findAllElements('exclude')
      .expand((e) => e.findElements('regex'))
      .length;
  _check(
    excludeRegexCount > defaultExcludeRegexCount,
    'dartExcludeStringsConfiguration() should define string exclusion regexes',
  );

  final fullDoc = XmlDocument.parse(full);
  final root = fullDoc.rootElement;
  _check(root.name.local == 'mutations', 'fullXMLFile() root != <mutations>');
  for (final section in const [
    'files',
    'directories',
    'commands',
    'rules',
    'exclude',
    'engine',
    'threshold',
  ]) {
    _check(
      root.findElements(section).isNotEmpty,
      'fullXMLFile() missing <$section>',
    );
  }

  _pass('REQ-02', 'Built-in XML Configurations & Rules');
}

Future<void> _runReq03() async {
  _check(
    primary.MutationEngine.values.contains(primary.MutationEngine.regex) &&
        primary.MutationEngine.values.contains(primary.MutationEngine.ast),
    'MutationEngine missing regex or ast',
  );
  _check(
    primary.TestSelection.values.contains(primary.TestSelection.none) &&
        primary.TestSelection.values.contains(primary.TestSelection.imports),
    'TestSelection missing none or imports',
  );
  _check(
    primary.UntestedPolicy.values.contains(primary.UntestedPolicy.fullSuite) &&
        primary.UntestedPolicy.values.contains(primary.UntestedPolicy.skip),
    'UntestedPolicy missing fullSuite or skip',
  );
  _check(
    primary.ReportFormat.values.length == 8 &&
        primary.ReportFormat.values.toSet().containsAll(const {
          primary.ReportFormat.HTML,
          primary.ReportFormat.MARKDOWN,
          primary.ReportFormat.XML,
          primary.ReportFormat.JUNIT,
          primary.ReportFormat.XUNIT,
          primary.ReportFormat.JSON,
          primary.ReportFormat.ALL,
          primary.ReportFormat.NONE,
        }),
    'ReportFormat values mismatch: ${primary.ReportFormat.values}',
  );
  _pass('REQ-03', 'Core Enums & Report Formats');
}

Future<void> _runReq04() async {
  final knownIds = <String>{
    primary.AstRuleIds.arithAdd,
    primary.AstRuleIds.arithSub,
    primary.AstRuleIds.arithMul,
    primary.AstRuleIds.arithDiv,
    primary.AstRuleIds.arithTruncDiv,
    primary.AstRuleIds.arithMod,
    primary.AstRuleIds.opEq,
    primary.AstRuleIds.opNeq,
    primary.AstRuleIds.opLt,
    primary.AstRuleIds.opLeq,
    primary.AstRuleIds.opGt,
    primary.AstRuleIds.opGeq,
    primary.AstRuleIds.logicalAnd,
    primary.AstRuleIds.logicalOr,
    primary.AstRuleIds.addAssign,
    primary.AstRuleIds.subAssign,
    primary.AstRuleIds.mulAssign,
    primary.AstRuleIds.divAssign,
    primary.AstRuleIds.boolLiteral,
    primary.AstRuleIds.ifCondition,
    primary.AstRuleIds.collectionClear,
    primary.AstRuleIds.removeVoidCall,
    primary.AstRuleIds.swapArguments,
  };

  final seen = <String>{};
  for (final primary.AstRuleDefinition def in primary.astRuleDefinitions) {
    _check(
      def.id.startsWith('builtin.ast.'),
      'AST rule id does not start with builtin.ast.: "${def.id}"',
    );
    _check(seen.add(def.id), 'Duplicate AST rule id detected: "${def.id}"');
  }
  _check(
    seen.length == knownIds.length && seen.containsAll(knownIds),
    'astRuleDefinitions IDs differ from AstRuleIds constants',
  );

  const validDart3 = '''
sealed class Shape {}
final class Circle extends Shape {
  Circle(this.radius);
  final double radius;
}
(double, String) describe(Shape shape) => switch (shape) {
  Circle(:final radius) => (radius * radius, 'circle'),
};
''';
  primary.validateDartSource('valid_sample.dart', validDart3);

  var failedMalformed = false;
  String? malformedMessage;
  try {
    primary.validateDartSource('broken_sample.dart', 'int broken( {');
  } catch (e) {
    failedMalformed = true;
    malformedMessage = e.toString();
  }
  _check(failedMalformed, 'validateDartSource accepted malformed Dart');
  _check(
    malformedMessage!.contains('broken_sample.dart'),
    'validateDartSource diagnostic did not name file: $malformedMessage',
  );

  var failedBadToken = false;
  try {
    primary.validateDartSource('bad_utf8.dart', '\uFFFD final x = ;');
  } catch (e) {
    failedBadToken = e.toString().contains('bad_utf8.dart');
  }
  _check(
    failedBadToken,
    'validateDartSource did not fail loudly with filename for corrupt token input',
  );

  _pass('REQ-04', 'AST Rule Catalog & Dart Validation');
}

Future<void> _runReq05() async {
  const sample = r'''
import 'dart:core';

/// Doc comment with executable-looking math: a + b == c
@Deprecated('do not mutate == or +')
int compute(int a, int b, int c) {
  final tag = 'webview-session a + b == c';
  final re = RegExp(r'[A-Za-z0-9+/=]');
  final msg = 'sum=${a + b}';
  if (a == b && c > 0 && tag.isNotEmpty && re.hasMatch(msg)) {
    return a + b;
  }
  return a - c;
}
''';

  final importLineEnd = sample.indexOf('\n');
  final commentStart = sample.indexOf('/// Doc comment');
  final commentEnd = sample.indexOf('\n', commentStart);
  final annotationStart = sample.indexOf('@Deprecated');
  final annotationEnd = sample.indexOf('\n', annotationStart);
  final tagStart = sample.indexOf("'webview-session");
  final tagEnd = sample.indexOf("';", tagStart) + 1;
  final regexStart = sample.indexOf("r'[A-Za-z0-9+/=]'");
  final regexEnd = regexStart + "r'[A-Za-z0-9+/=]'".length;
  final interpStart = sample.indexOf("'sum=\${a + b}'");
  final interpEnd = interpStart + "'sum=\${a + b}'".length;

  final forbiddenRanges = <(String, int, int)>[
    ('import directive', 0, importLineEnd),
    ('doc comment', commentStart, commentEnd),
    ('annotation', annotationStart, annotationEnd),
    ('string literal', tagStart, tagEnd),
    ('regex literal', regexStart, regexEnd),
  ];

  final pattern = primary.AstPattern(primary.AstRuleIds.arithAdd);
  final matches = pattern.allMatches(sample).toList();
  _check(matches.isNotEmpty, 'Expected AstPattern(arithAdd) to match a + b');
  final replacer = primary.AstReplacement();
  for (final m in matches) {
    final astMatch = m as primary.AstMatch;
    final mutated = replacer.replace(sample, astMatch);
    _check(mutated != sample, 'AstReplacement did not modify source');
    _check(
      mutated.substring(
            astMatch.start,
            astMatch.start + astMatch.replacement.length,
          ) ==
          astMatch.replacement,
      'AstReplacement applied at wrong offset',
    );
  }

  final mutations = primary.createAstMutations();
  var foundExecutableEq = false;
  var foundExecutableAdd = false;
  var touchedInterpolatedString = false;
  var interpMutationParses = false;

  for (final mutation in mutations) {
    for (final m in mutation.pattern.allMatches(sample)) {
      final astMatch = m as primary.AstMatch;
      for (final (label, start, end) in forbiddenRanges) {
        final overlaps = astMatch.start < end && astMatch.end > start;
        _check(
          !overlaps,
          'AST rule ${mutation.id} mutated $label at ${astMatch.start}..${astMatch.end}: "${sample.substring(astMatch.start, astMatch.end)}"',
        );
      }
      if (astMatch.start < interpEnd && astMatch.end > interpStart) {
        touchedInterpolatedString = true;
        final mutated = replacer.replace(sample, astMatch);
        primary.validateDartSource('interpolated_probe.dart', mutated);
        interpMutationParses = true;
      }
      if (mutation.id == primary.AstRuleIds.opEq) {
        foundExecutableEq = true;
      }
      if (mutation.id == primary.AstRuleIds.arithAdd) {
        foundExecutableAdd = true;
      }
    }
  }
  _check(foundExecutableEq, 'Expected AST opEq match in executable code');
  _check(foundExecutableAdd, 'Expected AST arithAdd match in executable code');

  final withoutEq = primary.createAstMutations(
    disabledRules: {primary.AstRuleIds.opEq},
  );
  _check(
    withoutEq.length == mutations.length - 1,
    'Disabling opEq should remove exactly one mutation rule',
  );
  _check(
    withoutEq.every((m) => m.id != primary.AstRuleIds.opEq),
    'Disabled opEq rule still present',
  );

  _check(
    touchedInterpolatedString,
    'REQ-05 mutated inside interpolated string',
  );
  _check(interpMutationParses, 'REQ-05 mutated interpolated Dart still parses');
  stdout.writeln(
    '  note: interpolated string expression mutated=$touchedInterpolatedString',
  );
  _pass('REQ-05', 'AST Mutation Generation & Pattern Matching');
}

final class _TempSampleProject {
  _TempSampleProject(this.root);

  final Directory root;
  late final String dartExe = Platform.resolvedExecutable;

  static Future<_TempSampleProject> create() async {
    final dir = Directory.systemTemp.createTempSync('zmt_example_');
    final project = _TempSampleProject(dir);
    project._writeBaseFiles();
    await project._initGit();
    return project;
  }

  void _writeFile(String relativePath, String content) {
    final file = File(p.join(root.path, relativePath));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
  }

  String _readFile(String relativePath) =>
      File(p.join(root.path, relativePath)).readAsStringSync();

  void _writeBaseFiles() {
    _writeFile('pubspec.yaml', '''
name: sample_app
environment:
  sdk: '>=3.13.0 <4.0.0'
''');
    _writeFile('lib/calc.dart', '''
// Comment line with a + b == c
const label = 'add-tag a + b';

int add(int a, int b) {
  if (a > 0) {
    return a + b;
  }
  return a - b;
}
''');
    _writeFile('lib/untested.dart', '''
int doubleValue(int x) {
  return x + x;
}
''');
    _writeFile('lib/other.dart', '''
int unrelated(int x) {
  return x + 1;
}
''');
    _writeFile('test/calc_test.dart', '''
import 'dart:io';

import '../lib/calc.dart';

void main() {
  if (add(3, 5) != 8) {
    stderr.writeln('add(3,5) failed');
    exit(1);
  }
  if (add(0, 5) != -5) {
    stderr.writeln('add(0,5) failed');
    exit(1);
  }
}
''');
    _writeFile('test/weak_calc_test.dart', '''
import 'dart:io';

import '../lib/calc.dart';

void main() {
  // Intentionally weak: leaves every mutation on add(a, b) surviving.
  if (add(0, 0) != 0) {
    stderr.writeln('add(0,0) failed');
    exit(1);
  }
}
''');
    _writeFile('tool/run_tests.dart', '''
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

/// Expands a test root directory to its `_*_test.dart` files, sorted for a
/// deterministic order. Returns an empty list when the root does not exist or
/// holds no test files (issue #100: the fixture runner must resolve directory
/// roots and the {tests} placeholder to concrete files, so the #90-expanded
/// directory root runs instead of aborting the baseline).
List<String> _testFilesIn(String root) {
  final dir = Directory(root);
  if (!dir.existsSync()) return const <String>[];
  return dir
      .listSync()
      .where((e) => e is File && e.path.endsWith('_test.dart'))
      .map((e) => e.path)
      .toList()
    ..sort();
}

Future<void> main(List<String> args) async {
  var jsonMode = false;
  String? logFile;
  final rawTargets = <String>[];
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--reporter' && i + 1 < args.length) {
      jsonMode = args[++i] == 'json';
    } else if (arg == '--fail-fast') {
      continue;
    } else if (arg.startsWith('--log=')) {
      logFile = arg.substring('--log='.length);
    } else {
      rawTargets.add(arg);
    }
  }
  // Resolve every target to concrete test files (issue #100): a directory root
  // (what #90's {tests} expansion produces) and the {tests} placeholder both
  // expand to the root's *_test.dart files, so the literal placeholder never
  // reaches the test process and a directory root runs its test files.
  final files = <String>[];
  for (final t in rawTargets) {
    if (t == '{tests}') {
      files.addAll(_testFilesIn('test'));
    } else {
      final dir = Directory(t);
      files.addAll(dir.existsSync() ? _testFilesIn(t) : [t]);
    }
  }
  if (files.isEmpty) files.addAll(_testFilesIn('test'));
  if (files.isEmpty) files.add('test/calc_test.dart');
  if (logFile != null) {
    File(logFile).writeAsStringSync(
      '\${files.join(",")}\\n',
      mode: FileMode.append,
    );
  }
  var failed = false;
  for (var i = 0; i < files.length; i++) {
    final testFile = files[i];
    final sw = Stopwatch()..start();
    final res = await Process.run(Platform.resolvedExecutable, [testFile]);
    sw.stop();
    final ok = res.exitCode == 0;
    if (jsonMode) {
      stdout.writeln(jsonEncode({
        'type': 'suite',
        'suite': {'id': i, 'path': testFile},
      }));
      stdout.writeln(jsonEncode({
        'type': 'testStart',
        'test': {'id': i, 'name': testFile, 'suiteID': i},
      }));
      stdout.writeln(jsonEncode({
        'type': 'testDone',
        'testID': i,
        'result': ok ? 'success' : 'failure',
        'time': sw.elapsedMilliseconds,
      }));
      stdout.writeln(jsonEncode({'type': 'done', 'success': ok}));
    }
    if (!ok) {
      failed = true;
      break;
    }
  }
  exit(failed ? 1 : 0);
}
''');
  }

  String writeConfig(
    String name, {
    List<String> files = const ['lib/calc.dart'],
    String testCommand = '',
    bool includeFailThreshold = false,
    String? selectTestsAttr,
    bool jsonReporter = false,
    String? logFile,
    bool weak = false,
  }) {
    final fileElements = files.map((f) => '    <file>$f</file>').join('\n');
    final cmdText = testCommand.isNotEmpty
        ? testCommand
        : _defaultCommand(
            jsonReporter: jsonReporter,
            logFile: logFile,
            weak: weak,
          );
    final attrs = <String>[
      'group="test"',
      'expected-return="0"',
      'working-directory="."',
      if (selectTestsAttr != null) 'select-tests="$selectTestsAttr"',
      if (jsonReporter) 'reporter="json"',
    ].join(' ');
    final threshold = includeFailThreshold
        ? '''
  <threshold failure="80">
    <rating over="95" name="A"/>
    <rating over="80" name="B"/>
    <rating over="0" name="F"/>
  </threshold>'''
        : '';
    final content =
        '''<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2">
  <files>
$fileElements
  </files>
  <commands>
    <command $attrs>$cmdText</command>
  </commands>
$threshold
</mutations>
''';
    _writeFile(name, content);
    return name;
  }

  String _defaultCommand({
    bool jsonReporter = false,
    String? logFile,
    bool weak = false,
  }) {
    final parts = <String>[
      dartExe,
      'tool/run_tests.dart',
      if (jsonReporter) '--reporter json',
      if (logFile != null) '--log=$logFile',
      weak ? 'test/weak_calc_test.dart' : '{tests}',
    ];
    return parts.join(' ');
  }

  String writeStrongFixedConfig(
    String name, {
    List<String> files = const ['lib/calc.dart'],
    bool jsonReporter = false,
    String? logFile,
    bool weak = false,
    bool usePlaceholder = false,
    String? selectTestsAttr,
  }) {
    final target = usePlaceholder
        ? '{tests}'
        : (weak ? 'test/weak_calc_test.dart' : 'test/calc_test.dart');
    final parts = <String>[
      dartExe,
      'tool/run_tests.dart',
      if (jsonReporter) '--reporter json',
      if (logFile != null) '--log=$logFile',
      target,
    ];
    return writeConfig(
      name,
      files: files,
      testCommand: parts.join(' '),
      jsonReporter: jsonReporter,
      selectTestsAttr: selectTestsAttr,
    );
  }

  Future<void> _initGit() async {
    final commands = [
      ['init'],
      ['config', 'user.email', 'example@local.invalid'],
      ['config', 'user.name', 'Example Runner'],
      ['add', '.'],
      ['commit', '-m', 'initial sample'],
    ];
    for (final args in commands) {
      final res = await Process.run('git', args, workingDirectory: root.path);
      _check(
        res.exitCode == 0,
        'git ${args.join(" ")} failed (${res.exitCode}): ${res.stderr}',
      );
    }
  }

  Future<T> inDirectory<T>(Future<T> Function() action) async {
    final previous = Directory.current;
    Directory.current = root;
    try {
      return await action();
    } finally {
      Directory.current = previous;
    }
  }

  void dispose() {
    if (root.existsSync()) {
      root.deleteSync(recursive: true);
    }
  }
}

Future<void> _runReq06(_TempSampleProject project) async {
  await project.inDirectory(() async {
    final originalBytes = project._readFile('lib/calc.dart');
    final config = project.writeStrongFixedConfig('config_dry.xml');
    final builtinRulesPath = 'builtin_rules_dump.xml';
    project._writeFile(builtinRulesPath, primary.builtinMutationRules());
    final customRulesPath = 'custom_rules.xml';
    project._writeFile(
      customRulesPath,
      '''<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2">
  <rules>
    <literal text="return a + b;" id="custom.add">
      <mutation text="return a - b;"/>
    </literal>
  </rules>
</mutations>
''',
    );

    final regexRun = primary.MutationTest(
      [config],
      'out_req06_regex',
      false,
      true,
      primary.ReportFormat.NONE,
      quiet: true,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    await regexRun.runMutationTest();
    _check(regexRun.total > 0, 'REQ-06 regex dry census found 0 mutants');

    final astRun = primary.MutationTest(
      [config],
      'out_req06_ast',
      false,
      true,
      primary.ReportFormat.NONE,
      quiet: true,
      engine: primary.MutationEngine.ast,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    await astRun.runMutationTest();
    _check(astRun.total > 0, 'REQ-06 ast dry census found 0 mutants');
    final astMutants = await astRun.plan();
    _check(
      astMutants.mutants.every((m) => m.line >= 4),
      'REQ-06 ast engine mutated comment/header lines in lib/calc.dart',
    );

    final excludeStringsRun = primary.MutationTest(
      [config],
      'out_req06_excl',
      false,
      true,
      primary.ReportFormat.NONE,
      quiet: true,
      excludeStrings: true,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    await excludeStringsRun.runMutationTest();
    _check(
      excludeStringsRun.total <= regexRun.total,
      'REQ-06 excludeStrings increased mutant count',
    );

    final customOnly = primary.MutationTest(
      [config],
      'out_req06_custom',
      false,
      true,
      primary.ReportFormat.NONE,
      ruleFiles: [customRulesPath],
      builtinRules: false,
      quiet: true,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    await customOnly.runMutationTest();
    _check(
      customOnly.total == 1,
      'REQ-06 custom-only rule file expected 1 mutant, got ${customOnly.total}',
    );

    final customPlusBuiltin = primary.MutationTest(
      [config],
      'out_req06_custom_builtin',
      false,
      true,
      primary.ReportFormat.NONE,
      ruleFiles: [customRulesPath, builtinRulesPath],
      builtinRules: false,
      quiet: true,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    await customPlusBuiltin.runMutationTest();
    _check(
      customPlusBuiltin.total == regexRun.total + 1,
      'REQ-06 custom + builtinRules XML expected ${regexRun.total + 1}, got ${customPlusBuiltin.total}',
    );

    final changedEmpty = primary.MutationTest(
      [config],
      'out_req06_changed',
      false,
      true,
      primary.ReportFormat.NONE,
      quiet: true,
      changedSince: 'HEAD',
      projectRoot: project.root.path,
    );
    await changedEmpty.runMutationTest();
    _check(
      changedEmpty.total == 0,
      'REQ-06 changedSince HEAD on clean repo expected 0, got ${changedEmpty.total}',
    );

    _check(
      project._readFile('lib/calc.dart') == originalBytes,
      'REQ-06 dry runs modified lib/calc.dart',
    );

    // Battle-test probe: local scope refusal when GITHUB_ACTIONS is unset.
    if (Platform.environment['GITHUB_ACTIONS'] != 'true') {
      var refused = false;
      try {
        final unguarded = primary.MutationTest(
          [config],
          'out_req06_unguarded',
          false,
          false,
          primary.ReportFormat.NONE,
          quiet: true,
          projectRoot: project.root.path,
        );
        await unguarded.runMutationTest();
      } catch (e) {
        refused = e.toString().contains('changed-since');
      }
      _check(
        refused,
        'REQ-06 unguarded local MutationTest did not refuse full run',
      );
    }
  });

  _pass(
    'REQ-06',
    'Programmatic MutationTest Dry Census & Built-in/Custom Rules',
  );
}

Future<void> _runReq07(_TempSampleProject project) async {
  await project.inDirectory(() async {
    final originalBytes = project._readFile('lib/calc.dart');
    final strongConfig = project.writeStrongFixedConfig('config_strong.xml');
    final weakConfig = project.writeStrongFixedConfig(
      'config_weak.xml',
      weak: true,
    );

    final strong = primary.MutationTest(
      [strongConfig],
      'out_req07_all',
      false,
      false,
      primary.ReportFormat.ALL,
      quiet: true,
      engine: primary.MutationEngine.ast,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    final strongOk = await strong.runMutationTest();
    _check(
      strongOk,
      'REQ-07 strong suite expected true (found=${strong.reporter.foundMutations}, undetected=${strong.reporter.undetectedMutations})',
    );
    _check(
      project._readFile('lib/calc.dart') == originalBytes,
      'REQ-07 strong run did not restore lib/calc.dart',
    );

    final outDir = Directory('out_req07_all');
    _check(
      outDir.existsSync(),
      'REQ-07 ReportFormat.ALL output directory missing',
    );
    final outNames = outDir.listSync().map((e) => p.basename(e.path)).toSet();
    for (final expected in const [
      'mutation-test-report.json',
      'mutation-test-report.xml',
      'mutation-test-report.md',
      'mutation-test.junit.xml',
      'mutation-test.xunit.xml',
      'mutation-test-report.html',
    ]) {
      _check(
        outNames.contains(expected),
        'REQ-07 missing expected report "$expected" in $outNames',
      );
    }

    final weak = primary.MutationTest(
      [weakConfig],
      'out_req07_weak',
      false,
      false,
      primary.ReportFormat.JSON,
      quiet: true,
      engine: primary.MutationEngine.ast,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    final weakOk = await weak.runMutationTest();
    _check(!weakOk, 'REQ-07 weak suite unexpectedly returned true');
    _check(
      weak.reporter.undetectedMutations > 0,
      'REQ-07 weak suite recorded 0 undetected mutations',
    );
    _check(
      project._readFile('lib/calc.dart') == originalBytes,
      'REQ-07 weak run did not restore lib/calc.dart',
    );

    final det1 = primary.MutationTest(
      [strongConfig],
      'out_req07_det1',
      false,
      false,
      primary.ReportFormat.JSON,
      quiet: true,
      engine: primary.MutationEngine.ast,
      deterministic: true,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    final det2 = primary.MutationTest(
      [strongConfig],
      'out_req07_det2',
      false,
      false,
      primary.ReportFormat.JSON,
      quiet: true,
      engine: primary.MutationEngine.ast,
      deterministic: true,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    _check(await det1.runMutationTest(), 'REQ-07 det1 failed');
    _check(await det2.runMutationTest(), 'REQ-07 det2 failed');
    final j1 = File('out_req07_det1/mutation-test-report.json')
        .readAsStringSync();
    final j2 = File('out_req07_det2/mutation-test-report.json')
        .readAsStringSync();
    _check(
      j1 == j2,
      'REQ-07 deterministic JSON reports differed between identical runs',
    );
  });

  _pass(
    'REQ-07',
    'Programmatic MutationTest Live Sweep, All Formats & Determinism',
  );
}

Future<void> _runReq08(_TempSampleProject project) async {
  await project.inDirectory(() async {
    final skipLog = 'req08_skip.log';
    project._writeFile(skipLog, '');
    final untestedConfig = project.writeStrongFixedConfig(
      'config_req08_skip.xml',
      files: ['lib/untested.dart'],
      usePlaceholder: true,
      logFile: skipLog,
    );
    final skipRun = primary.MutationTest(
      [untestedConfig],
      'out_req08_skip',
      false,
      false,
      primary.ReportFormat.NONE,
      quiet: true,
      engine: primary.MutationEngine.ast,
      selectTests: primary.TestSelection.imports,
      untestedPolicy: primary.UntestedPolicy.skip,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    await skipRun.runMutationTest();
    _check(
      skipRun.reporter.totalNotCovered > 0 &&
          skipRun.reporter.totalNotCovered == skipRun.reporter.totalMutations,
      'REQ-08 UntestedPolicy.skip did not mark all mutants not-covered (${skipRun.reporter.totalNotCovered}/${skipRun.reporter.totalMutations})',
    );
    // #90 expands {tests} on the baseline; the fixture runner resolves it to
    // concrete test files. UntestedPolicy.skip must run the baseline exactly
    // once (expanded, no literal placeholder) and never re-run the suite
    // per-mutant for the untested file; all its mutants stay not-covered
    // (asserted above via totalNotCovered == totalMutations).
    final skipLines = project
        ._readFile(skipLog)
        .split('\n')
        .where((line) => line.trim().isNotEmpty)
        .toList();
    _check(
      skipLines.length == 1 &&
          skipLines[0] != '{tests}' &&
          !skipLines[0].contains('{tests}') &&
          skipLines[0].contains('_test.dart'),
      'REQ-08 UntestedPolicy.skip baseline did not run once expanded to test files without per-mutant runs: $skipLines',
    );

    final fullLog = 'req08_full.log';
    project._writeFile(fullLog, '');
    final fullConfig = project.writeStrongFixedConfig(
      'config_req08_full.xml',
      files: ['lib/untested.dart'],
      usePlaceholder: true,
      logFile: fullLog,
    );
    final fullRun = primary.MutationTest(
      [fullConfig],
      'out_req08_full',
      false,
      false,
      primary.ReportFormat.NONE,
      quiet: true,
      engine: primary.MutationEngine.ast,
      selectTests: primary.TestSelection.imports,
      untestedPolicy: primary.UntestedPolicy.fullSuite,
      alwaysRunTests: ['test/calc_test.dart'],
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    await fullRun.runMutationTest();
    _check(
      project._readFile(fullLog).contains('test/calc_test.dart'),
      'REQ-08 fullSuite + alwaysRunTests did not execute test/calc_test.dart',
    );

    // LCOV filtering: mark line 6 (return a + b;) hit=1 and line 8 (return a - b;) hit=0.
    final lcovPath = 'lcov.info';
    project._writeFile(lcovPath, '''TN:
SF:lib/calc.dart
DA:6,1
DA:8,0
end_of_record
''');
    final calcConfig = project.writeStrongFixedConfig(
      'config_req08_lcov.xml',
      jsonReporter: true,
      usePlaceholder: true,
    );
    final lcovRun = primary.MutationTest(
      [calcConfig],
      'out_req08_lcov',
      false,
      false,
      primary.ReportFormat.NONE,
      quiet: true,
      engine: primary.MutationEngine.ast,
      coverage: lcovPath,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    await lcovRun.runMutationTest();
    _check(
      lcovRun.reporter.totalNotCovered > 0,
      'REQ-08 LCOV DA:8,0 did not mark any mutant not covered',
    );
    _check(
      lcovRun.reporter.foundMutations > 0,
      'REQ-08 LCOV DA:6,1 did not execute covered mutants',
    );

    // Per-test coverage write + replay with missing line fallback probe.
    final perTestJson = 'per_test_coverage.json';
    final writeRun = primary.MutationTest(
      [calcConfig],
      'out_req08_pt_write',
      false,
      false,
      primary.ReportFormat.NONE,
      quiet: true,
      engine: primary.MutationEngine.ast,
      selectTests: primary.TestSelection.imports,
      writePerTestCoverage: perTestJson,
      failFastTests: true,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    final writeOk = await writeRun.runMutationTest();
    _check(writeOk, 'REQ-08 writePerTestCoverage run failed');
    _check(
      File(perTestJson).existsSync(),
      'REQ-08 writePerTestCoverage did not write $perTestJson',
    );
    final decoded = jsonDecode(File(perTestJson).readAsStringSync()) as Map;
    _check(
      decoded.containsKey('lib/calc.dart'),
      'REQ-08 per-test coverage JSON missing lib/calc.dart: $decoded',
    );
    // Battle-test probe: missing line entry falls back to file-level suite
    // instead of skipping the mutant.
    final partialMap = Map<String, dynamic>.from(decoded);
    final lineMap = Map<String, dynamic>.from(
      partialMap['lib/calc.dart'] as Map,
    );
    _check(lineMap.isNotEmpty, 'REQ-08 per-test coverage recorded 0 lines');
    lineMap.remove(lineMap.keys.first);
    partialMap['lib/calc.dart'] = lineMap;
    final partialPerTestJson = 'per_test_coverage_partial.json';
    project._writeFile(partialPerTestJson, jsonEncode(partialMap));

    final replayRun = primary.MutationTest(
      [calcConfig],
      'out_req08_pt_replay',
      false,
      false,
      primary.ReportFormat.NONE,
      quiet: true,
      engine: primary.MutationEngine.ast,
      selectTests: primary.TestSelection.imports,
      perTestCoverage: partialPerTestJson,
      failFastTests: true,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    _check(
      await replayRun.runMutationTest(),
      'REQ-08 perTestCoverage replay run failed',
    );
    _check(
      replayRun.reporter.totalNotCovered == 0,
      'REQ-08 missing line in perTestCoverage marked ${replayRun.reporter.totalNotCovered}/${replayRun.reporter.totalMutations} mutant(s) not covered',
    );
    _check(
      replayRun.reporter.totalMutations == writeRun.reporter.totalMutations &&
          replayRun.reporter.foundMutations == writeRun.reporter.foundMutations,
      'REQ-08 perTestCoverage replay diverged from writeRun '
      '(replay=${replayRun.reporter.foundMutations}/${replayRun.reporter.totalMutations}, '
      'write=${writeRun.reporter.foundMutations}/${writeRun.reporter.totalMutations})',
    );
  });

  _pass('REQ-08', 'Selection, Policies, Per-Test Coverage & LCOV Filtering');
}

Future<void> _runReq09(_TempSampleProject project) async {
  await project.inDirectory(() async {
    final originalBytes = project._readFile('lib/calc.dart');
    final strongConfig = project.writeStrongFixedConfig(
      'config_req09_strong.xml',
      usePlaceholder: true,
      selectTestsAttr: 'imports',
    );
    final weakConfig = project.writeStrongFixedConfig(
      'config_req09_weak.xml',
      weak: true,
    );
    final cacheDir = 'mutant_cache';
    final cacheWrite = primary.MutationTest(
      [strongConfig],
      'out_req09_cw',
      false,
      false,
      primary.ReportFormat.NONE,
      quiet: true,
      engine: primary.MutationEngine.ast,
      selectTests: primary.TestSelection.imports,
      cacheDirectory: cacheDir,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    _check(await cacheWrite.runMutationTest(), 'REQ-09 cache write run failed');
    final cacheFilesBefore = Directory(cacheDir)
        .listSync(recursive: true)
        .whereType<File>()
        .map((f) => f.path)
        .toSet();
    _check(cacheFilesBefore.isNotEmpty, 'REQ-09 cache directory is empty');

    final cacheReplay = primary.MutationTest(
      [strongConfig],
      'out_req09_cr',
      false,
      false,
      primary.ReportFormat.NONE,
      quiet: true,
      engine: primary.MutationEngine.ast,
      selectTests: primary.TestSelection.imports,
      cacheDirectory: cacheDir,
      cacheReadOnly: true,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    _check(
      await cacheReplay.runMutationTest(),
      'REQ-09 cacheReadOnly replay failed',
    );
    _check(
      cacheReplay.reporter.cacheHits == cacheReplay.reporter.totalMutations &&
          cacheReplay.reporter.cacheMisses == 0,
      'REQ-09 expected all cache hits (${cacheReplay.reporter.cacheHits}/${cacheReplay.reporter.totalMutations}), misses=${cacheReplay.reporter.cacheMisses}',
    );
    final cacheFilesAfter = Directory(cacheDir)
        .listSync(recursive: true)
        .whereType<File>()
        .map((f) => f.path)
        .toSet();
    _check(
      cacheFilesBefore.length == cacheFilesAfter.length &&
          cacheFilesBefore.containsAll(cacheFilesAfter),
      'REQ-09 cacheReadOnly modified cache files',
    );

    // Probe: editing unrelated lib/other.dart keeps scoped cache hits intact.
    final otherOriginal = project._readFile('lib/other.dart');
    project._writeFile(
      'lib/other.dart',
      '$otherOriginal\n// unrelated edit for scoped cache check\n',
    );
    try {
      final scopedReplay = primary.MutationTest(
        [strongConfig],
        'out_req09_scoped',
        false,
        false,
        primary.ReportFormat.NONE,
        quiet: true,
        engine: primary.MutationEngine.ast,
        selectTests: primary.TestSelection.imports,
        cacheDirectory: cacheDir,
        cacheReadOnly: true,
        allowLocalFull: true,
        projectRoot: project.root.path,
      );
      _check(
        await scopedReplay.runMutationTest(),
        'REQ-09 scoped cache replay after unrelated edit failed',
      );
      _check(
        scopedReplay.reporter.cacheHits == scopedReplay.reporter.totalMutations,
        'REQ-09 unrelated edit invalidated scoped cache (${scopedReplay.reporter.cacheHits}/${scopedReplay.reporter.totalMutations})',
      );
    } finally {
      project._writeFile('lib/other.dart', otherOriginal);
    }

    // Resume journal
    final resumePath = 'resume.journal';
    final journalRun1 = primary.MutationTest(
      [strongConfig],
      'out_req09_j1',
      false,
      false,
      primary.ReportFormat.NONE,
      quiet: true,
      engine: primary.MutationEngine.ast,
      resumeFile: resumePath,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    _check(await journalRun1.runMutationTest(), 'REQ-09 journal run 1 failed');
    _check(File(resumePath).existsSync(), 'REQ-09 resume journal not created');
    final journalRun2 = primary.MutationTest(
      [strongConfig],
      'out_req09_j2',
      false,
      false,
      primary.ReportFormat.NONE,
      quiet: true,
      engine: primary.MutationEngine.ast,
      resumeFile: resumePath,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    _check(await journalRun2.runMutationTest(), 'REQ-09 journal run 2 failed');
    _check(
      journalRun2.reporter.resumeSkips == journalRun2.reporter.totalMutations,
      'REQ-09 expected all mutants resumed (${journalRun2.reporter.resumeSkips}/${journalRun2.reporter.totalMutations})',
    );

    // Bail / maxSurvivors: 1
    final bailRun = primary.MutationTest(
      [weakConfig],
      'out_req09_bail',
      false,
      false,
      primary.ReportFormat.NONE,
      quiet: true,
      engine: primary.MutationEngine.ast,
      maxSurvivors: 1,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    final bailOk = await bailRun.runMutationTest();
    _check(!bailOk, 'REQ-09 bail run unexpectedly succeeded');
    _check(bailRun.bailTriggered, 'REQ-09 bailTriggered was false');
    _check(
      bailRun.reporter.undetectedMutations == 1,
      'REQ-09 maxSurvivors: 1 recorded ${bailRun.reporter.undetectedMutations} survivors',
    );
    _check(
      bailRun.reporter.totalMutations < bailRun.total,
      'REQ-09 maxSurvivors: 1 did not stop early (${bailRun.reporter.totalMutations}/${bailRun.total})',
    );

    // Parallel + sandbox isolation
    final parallelRun = primary.MutationTest(
      [strongConfig],
      'out_req09_parallel',
      false,
      false,
      primary.ReportFormat.NONE,
      quiet: true,
      engine: primary.MutationEngine.ast,
      concurrency: 2,
      sandbox: true,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    _check(
      await parallelRun.runMutationTest(),
      'REQ-09 parallel sandbox run failed',
    );
    _check(
      project._readFile('lib/calc.dart') == originalBytes,
      'REQ-09 parallel sandbox altered working tree lib/calc.dart',
    );

    // Schemata smoke run
    final schemataRun = primary.MutationTest(
      [strongConfig],
      'out_req09_schemata',
      false,
      false,
      primary.ReportFormat.NONE,
      quiet: true,
      engine: primary.MutationEngine.ast,
      schemata: true,
      allowLocalFull: true,
      projectRoot: project.root.path,
    );
    _check(
      await schemataRun.runMutationTest(),
      'REQ-09 schemata smoke run failed',
    );
    _check(
      project._readFile('lib/calc.dart') == originalBytes,
      'REQ-09 schemata altered working tree lib/calc.dart',
    );
  });

  _pass('REQ-09', 'Caching, Resume Journal, Bail, Parallel & Sandbox');
}

Map<String, String> _envWithoutGitHubActions() {
  final env = Map<String, String>.from(Platform.environment);
  env.remove('GITHUB_ACTIONS');
  return env;
}

Future<void> _runReq10() async {
  final snap = runCompatBarrelSmokeCheck();
  _check(
    snap.version == primary.mutationTestVersion(),
    'REQ-10 compat version mismatch',
  );
  _check(
    snap.license == primary.createLicenseText(),
    'REQ-10 compat license mismatch',
  );
  _check(
    snap.thresholds == primary.builtinThresholds(),
    'REQ-10 compat builtinThresholds mismatch',
  );
  _check(
    snap.rules == primary.builtinMutationRules(),
    'REQ-10 compat builtinMutationRules mismatch',
  );
  _check(
    snap.fullXml == primary.fullXMLFile(),
    'REQ-10 compat fullXMLFile mismatch',
  );
  _check(
    snap.excludeStringsXml == primary.dartExcludeStringsConfiguration(),
    'REQ-10 compat dartExcludeStringsConfiguration mismatch',
  );
  _check(
    snap.defaultConfigXml == primary.dartDefaultConfiguration(),
    'REQ-10 compat dartDefaultConfiguration mismatch',
  );
  _check(
    snap.engineValues.join(',') ==
        primary.MutationEngine.values.map((v) => v.name).join(','),
    'REQ-10 compat MutationEngine values mismatch',
  );
  _check(
    snap.selectionValues.join(',') ==
        primary.TestSelection.values.map((v) => v.name).join(','),
    'REQ-10 compat TestSelection values mismatch',
  );
  _check(
    snap.untestedValues.join(',') ==
        primary.UntestedPolicy.values.map((v) => v.name).join(','),
    'REQ-10 compat UntestedPolicy values mismatch',
  );
  _check(
    snap.formatValues.join(',') ==
        primary.ReportFormat.values.map((v) => v.name).join(','),
    'REQ-10 compat ReportFormat values mismatch',
  );
  _check(
    snap.astRuleIds.join(',') ==
        primary.astRuleDefinitions.map((d) => d.id).join(','),
    'REQ-10 compat astRuleDefinitions mismatch',
  );
  _check(snap.astMatchCount > 0, 'REQ-10 compat AstPattern matched 0 entries');
  _check(
    snap.astMutationCount == primary.createAstMutations().length,
    'REQ-10 compat createAstMutations count mismatch',
  );
  _check(snap.concurrencyFour == 4, 'REQ-10 compat parseConcurrency("4") != 4');
  _check(snap.mutationTestDry, 'REQ-10 compat MutationTest.dry != true');

  _pass('REQ-10', 'Compatibility Shim Barrel Smoke Test');
}

String _resolvePackageConfigPath(String repoRoot) {
  final active = Isolate.packageConfigSync;
  if (active != null && active.isScheme('file')) {
    return active.toFilePath();
  }
  return p.join(repoRoot, 'example', '.dart_tool', 'package_config.json');
}

Future<String> _prepareCliKernel(
  _TempSampleProject project,
  String cliScript,
  String packageConfigPath,
  String snapshotName,
) async {
  final snapshotPath = p.join(project.root.path, snapshotName);
  final compileRes = await Process.run(
    project.dartExe,
    ['--packages=$packageConfigPath', '--snapshot=$snapshotPath', cliScript],
    workingDirectory: project.root.path,
    environment: _envWithoutGitHubActions(),
  );
  _check(
    compileRes.exitCode == 0,
    'Failed to snapshot $cliScript (${compileRes.exitCode}): ${compileRes.stderr}',
  );
  return snapshotPath;
}

/// Reads a shard JSON report and returns the set of mutant identity keys
/// (`file`, `line`, `startOffset`, `endOffset`, `ruleId`, `replacementIndex`).
Set<String> _shardMutantKeys(String rootPath, String outDir) {
  final report = File(p.join(rootPath, outDir, 'mutation-test-report.json'));
  _check(report.existsSync(), 'shard report missing: ${report.path}');
  final doc = jsonDecode(report.readAsStringSync()) as Map<String, dynamic>;
  final mutants = doc['mutants'] as List<dynamic>;
  return {
    for (final m in mutants)
      [
        (m as Map<String, dynamic>)['file'] as String,
        (m['line'] as int).toString(),
        (m['startOffset'] as int).toString(),
        (m['endOffset'] as int).toString(),
        (m['ruleId'] as String),
        (m['original'] as String),
        (m['mutated'] as String),
      ].join('\u0001'),
  };
}

Future<void> _runReq11(
  _TempSampleProject project,
  String repoRoot,
  String cliKernel,
) async {
  final localEnv = _envWithoutGitHubActions();
  final originalBytes = project._readFile('lib/calc.dart');

  Future<ProcessResult> runCli(List<String> args, {String? workingDirectory}) =>
      Process.run(
        project.dartExe,
        [cliKernel, ...args],
        workingDirectory: workingDirectory ?? project.root.path,
        environment: localEnv,
      );

  final versionRes = await runCli(['--version']);
  _check(
    versionRes.exitCode == 0,
    'REQ-11 --version exit=${versionRes.exitCode}',
  );
  _check(
    (versionRes.stdout as String).contains(primary.mutationTestVersion()),
    'REQ-11 --version stdout mismatch: ${versionRes.stdout}',
  );

  final aboutRes = await runCli(['--about']);
  _check(aboutRes.exitCode == 0, 'REQ-11 --about exit=${aboutRes.exitCode}');
  _check(
    (aboutRes.stdout as String).contains('Redistribution and use in source'),
    'REQ-11 --about missing license text',
  );

  final helpRes = await runCli(['--help']);
  _check(helpRes.exitCode == 0, 'REQ-11 --help exit=${helpRes.exitCode}');
  _check(
    (helpRes.stdout as String).contains('Usage :'),
    'REQ-11 --help missing usage',
  );

  final showRes = await runCli(['-s']);
  _check(showRes.exitCode == 0, 'REQ-11 -s exit=${showRes.exitCode}');
  XmlDocument.parse(showRes.stdout as String);

  final genRes = await runCli(['-g']);
  _check(genRes.exitCode == 0, 'REQ-11 -g exit=${genRes.exitCode}');
  XmlDocument.parse(genRes.stdout as String);

  final strongConfig = project.writeStrongFixedConfig(
    'config_req11_strong.xml',
  );
  final weakConfig = project.writeStrongFixedConfig(
    'config_req11_weak.xml',
    weak: true,
  );

  final dryRes = await runCli([
    '--dry',
    '--engine=ast',
    '-f',
    'none',
    strongConfig,
  ]);
  // WORKAROUND(dry-exit-code): https://github.com/arrrrny/zuraffa_mutation_test/issues/91 — .workarounds/dry-exit-code/workaround.md
  // CLI exits 1 on --dry whenever planned mutations > 0 because dry mutants record as Undetected.
  _check(
    dryRes.exitCode == 0 || dryRes.exitCode == 1,
    'REQ-11 --dry --engine=ast exit=${dryRes.exitCode} stderr=${dryRes.stderr}',
  );
  _check(
    (dryRes.stdout as String).contains('Planned ') &&
        !(dryRes.stdout as String).contains('Planned 0 mutations'),
    'REQ-11 --dry --engine=ast unexpected stdout: ${dryRes.stdout}',
  );
  if (dryRes.exitCode == 1) {
    stdout.writeln(
      '[WORKAROUND arrrrny/zuraffa_mutation_test#91] REQ-11 --dry exited 1 with >0 planned mutations',
    );
  }
  _check(
    project._readFile('lib/calc.dart') == originalBytes,
    'REQ-11 --dry modified lib/calc.dart',
  );

  // Local unguarded full run must fail closed with exit 2 and stderr message.
  final refusedRes = await runCli([strongConfig]);
  _check(
    refusedRes.exitCode == 2,
    'REQ-11 unguarded local run expected exit 2, got ${refusedRes.exitCode}',
  );
  _check(
    (refusedRes.stderr as String).contains('changed-since'),
    'REQ-11 unguarded local run did not write diagnostic to stderr: "${refusedRes.stderr}"',
  );
  _check(
    project._readFile('lib/calc.dart') == originalBytes,
    'REQ-11 unguarded local run modified lib/calc.dart',
  );

  // --changed-since HEAD on clean tree -> exit 0 no-op.
  final changedRes = await runCli(['--changed-since', 'HEAD', strongConfig]);
  _check(
    changedRes.exitCode == 0,
    'REQ-11 --changed-since HEAD exit=${changedRes.exitCode} stderr=${changedRes.stderr}',
  );

  // --allow-local-full --shard 1/2 and 2/2 with JSON deterministic output.
  final shard1Res = await runCli([
    '--allow-local-full',
    '--engine=ast',
    '--shard',
    '1/2',
    '-f',
    'json',
    '--deterministic',
    '-o',
    'out_req11_s1',
    strongConfig,
  ]);
  _check(
    shard1Res.exitCode == 0,
    'REQ-11 --shard 1/2 exit=${shard1Res.exitCode} stderr=${shard1Res.stderr}',
  );
  final shard2Res = await runCli([
    '--allow-local-full',
    '--engine=ast',
    '--shard',
    '2/2',
    '-f',
    'json',
    '--deterministic',
    '-o',
    'out_req11_s2',
    strongConfig,
  ]);
  _check(
    shard2Res.exitCode == 0,
    'REQ-11 --shard 2/2 exit=${shard2Res.exitCode} stderr=${shard2Res.stderr}',
  );

  // Partition check: the two shards must together cover the full planned set
  // with no overlap. dryRes is the unsharded ast dry census (same engine as
  // the shards above); its "Planned N mutations!" line is N. A shard
  // regression (empty or duplicated slice) would leave the union != N or
  // introduce overlap, and would otherwise pass silently.
  final censusMatch = RegExp(r'Planned (\d+) mutations!')
      .firstMatch(dryRes.stdout as String);
  _check(
    censusMatch != null,
    'REQ-11 dry census missing planned count: ${dryRes.stdout}',
  );
  final censusTotal = int.parse(censusMatch!.group(1)!);
  final shard1Keys = _shardMutantKeys(project.root.path, 'out_req11_s1');
  final shard2Keys = _shardMutantKeys(project.root.path, 'out_req11_s2');
  _check(
    shard1Keys.intersection(shard2Keys).isEmpty,
    'REQ-11 shards overlap on '
    '${shard1Keys.intersection(shard2Keys).length} mutant(s)',
  );
  final shardUnion = {...shard1Keys, ...shard2Keys};
  _check(
    shardUnion.length == censusTotal,
    'REQ-11 shard union ${shardUnion.length} != census $censusTotal',
  );

  // Weak suite -> exit 1 (survivor).
  final weakRes = await runCli([
    '--allow-local-full',
    '--engine=ast',
    '-f',
    'none',
    '-q',
    weakConfig,
  ]);
  _check(
    weakRes.exitCode == 1,
    'REQ-11 weak suite expected exit 1, got ${weakRes.exitCode} stderr=${weakRes.stderr}',
  );

  // Invalid CLI option values -> exit 2 with diagnostic on stderr.
  final badConc = await runCli(['--concurrency', '0']);
  _check(
    badConc.exitCode == 2,
    'REQ-11 --concurrency 0 expected exit 2, got ${badConc.exitCode}',
  );
  // WORKAROUND(concurrency-error-stdout): https://github.com/arrrrny/zuraffa_mutation_test/issues/92 — .workarounds/concurrency-error-stdout/workaround.md
  // bin/mutation_test.dart uses print() instead of handleCommandLineError() for invalid --concurrency.
  if ((badConc.stderr as String).contains('Invalid value for --concurrency')) {
    _check(true, '');
  } else {
    _check(
      (badConc.stdout as String).contains('Invalid value for --concurrency'),
      'REQ-11 --concurrency 0 missing diagnostic on both stdout and stderr',
    );
    stdout.writeln(
      '[WORKAROUND arrrrny/zuraffa_mutation_test#92] REQ-11 invalid --concurrency wrote error to stdout',
    );
  }
  for (final badArgs in const [
    ['--shard', '9/2'],
    ['--max-survivors', '0'],
  ]) {
    final badRes = await runCli(badArgs);
    _check(
      badRes.exitCode == 2,
      'REQ-11 ${badArgs.join(" ")} expected exit 2, got ${badRes.exitCode}',
    );
    _check(
      (badRes.stderr as String).contains('Error while parsing command line'),
      'REQ-11 ${badArgs.join(" ")} diagnostic missing on stderr (stdout="${badRes.stdout}", stderr="${badRes.stderr}")',
    );
  }

  // Battle-test probe: parse existing legacy fixture example/config.xml read-only.
  final legacyDry = await runCli([
    '-d',
    '-f',
    'none',
    'example/config.xml',
  ], workingDirectory: repoRoot);
  // WORKAROUND(dry-exit-code): https://github.com/arrrrny/zuraffa_mutation_test/issues/91 — .workarounds/dry-exit-code/workaround.md
  _check(
    legacyDry.exitCode == 0 || legacyDry.exitCode == 1,
    'REQ-11 legacy example/config.xml dry run failed (${legacyDry.exitCode}): ${legacyDry.stderr}',
  );
  _check(
    (legacyDry.stdout as String).contains('Planned 98 mutations!'),
    'REQ-11 legacy example/config.xml unexpected stdout: ${legacyDry.stdout}',
  );

  _pass('REQ-11', 'mutation_test CLI Subprocess');
}

Future<void> _runReq12(
  _TempSampleProject project,
  String oldCliKernel,
  String newCliKernel,
) async {
  final localEnv = _envWithoutGitHubActions();

  Future<ProcessResult> runScript(String script, List<String> args) =>
      Process.run(
        project.dartExe,
        [script, ...args],
        workingDirectory: project.root.path,
        environment: localEnv,
      );

  final strongConfig = project.writeStrongFixedConfig(
    'config_req12_strong.xml',
  );
  final weakConfig = project.writeStrongFixedConfig(
    'config_req12_weak.xml',
    weak: true,
  );
  final customRulesPath = 'req12_custom_rules.xml';
  project._writeFile(customRulesPath, '''<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2">
  <rules>
    <literal text="return a + b;" id="custom.req12.add">
      <mutation text="return a - b;"/>
    </literal>
  </rules>
</mutations>
''');

  for (final byteExactArgs in const [
    ['--version'],
    ['-s'],
  ]) {
    final a = await runScript(oldCliKernel, byteExactArgs);
    final b = await runScript(newCliKernel, byteExactArgs);
    _check(
      a.exitCode == 0 && b.exitCode == 0,
      'REQ-12 ${byteExactArgs.join(" ")} exit mismatch: ${a.exitCode} vs ${b.exitCode}',
    );
    _check(
      a.stdout == b.stdout && a.stderr == b.stderr,
      'REQ-12 ${byteExactArgs.join(" ")} output mismatch between CLIs',
    );
  }

  final parityCases = <List<String>>[
    ['--help'],
    ['--dry', '--engine=ast', '-f', 'none', strongConfig],
    [strongConfig],
    ['--allow-local-full', '--engine=ast', '-f', 'none', '-q', strongConfig],
    ['--allow-local-full', '--engine=ast', '-f', 'none', '-q', weakConfig],
    [
      '--dry',
      '-f',
      'none',
      '-r',
      customRulesPath,
      '-b',
      '--always-run-tests',
      'test/calc_test.dart',
      '--',
      strongConfig,
    ],
  ];
  for (final args in parityCases) {
    final a = await runScript(oldCliKernel, args);
    final b = await runScript(newCliKernel, args);
    _check(
      a.exitCode == b.exitCode,
      'REQ-12 parity exit mismatch for ${args.join(" ")}: ${a.exitCode} vs ${b.exitCode}\n'
      'old stderr: ${a.stderr}\nnew stderr: ${b.stderr}',
    );
    _check(
      (a.stderr as String).isNotEmpty == (b.stderr as String).isNotEmpty,
      'REQ-12 parity stderr routing mismatch for ${args.join(" ")}',
    );
  }

  _pass('REQ-12', 'zuraffa_mutation_test CLI Subprocess & Parity');
}

Future<void> main() async {
  final repoRoot = Directory(p.join('..')).absolute.path;
  final packageConfigPath = _resolvePackageConfigPath(repoRoot);
  await _runReq01();
  await _runReq02();
  await _runReq03();
  await _runReq04();
  await _runReq05();
  final project = await _TempSampleProject.create();
  try {
    await _runReq06(project);
    await _runReq07(project);
    await _runReq08(project);
    await _runReq09(project);
    await _runReq10();
    final oldCliKernel = await _prepareCliKernel(
      project,
      p.join(repoRoot, 'bin', 'mutation_test.dart'),
      packageConfigPath,
      'mutation_test.dill',
    );
    final newCliKernel = await _prepareCliKernel(
      project,
      p.join(repoRoot, 'bin', 'zuraffa_mutation_test.dart'),
      packageConfigPath,
      'zuraffa_mutation_test.dill',
    );
    await _runReq11(project, repoRoot, oldCliKernel);
    await _runReq12(project, oldCliKernel, newCliKernel);
  } finally {
    project.dispose();
  }
  stdout.writeln('ALL CHECKS PASSED');
}
