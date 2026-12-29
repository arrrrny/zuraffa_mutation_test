// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:convert';
import 'dart:io';

import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:zuraffa_mutation_test/src/reports/json_report.dart';
import 'package:zuraffa_mutation_test/src/reports/report_data.dart';
import 'package:zuraffa_mutation_test/src/reports/report_formats.dart';
import 'package:test/test.dart';

void main() {
  late ReportData data;
  late SystemInteractions system;
  late Directory out;

  setUp(() {
    system = SystemInteractions(false, true);
    data = ReportData(true, system);
    out = Directory.systemTemp.createTempSync('zmt-json-');
  });
  tearDown(() => out.deleteSync(recursive: true));

  void registerFiles() {
    data.startFileTest('a.dart', 'int a = 1;\n');
    data.startFileTest('empty.dart', 'int e = 2;\n');
    data.addInputFile('config.xml');
  }

  MutatedLine mutatedLine(
    int line,
    String text,
    Mutation mutation, {
    TestResult result = TestResult.Detected,
  }) {
    final mutated = MutatedLine(
      line,
      4,
      6,
      text,
      text.replaceRange(4, 6, '&&'),
      mutation,
    );
    return mutated;
  }

  test('U7: schema version and tool version present', () {
    registerFiles();
    writeJsonReport(out.path, data, system);
    final doc = jsonDecode(
      File('${out.path}/mutation-test-report.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(doc['schemaVersion'], 1);
    expect(doc['toolVersion'], isNotEmpty);
  });

  test('U8: summary counts match per-file totals', () {
    registerFiles();
    final mutation = Mutation(0, RegExp('1'));
    final line = mutatedLine(1, 'int a = 1;\n', mutation);
    data.addDetectedMutation('a.dart', line);
    writeJsonReport(out.path, data, system);
    final doc = jsonDecode(
      File('${out.path}/mutation-test-report.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final summary = doc['summary'] as Map<String, dynamic>;
    expect(summary['detected'], 1);
    expect(summary['undetected'], 0);
    expect(summary['total'], 1);
    final files = (doc['files'] as List).cast<Map<String, dynamic>>();
    final a = files.firstWhere((f) => f['path'] == 'a.dart');
    expect(a['detected'], 1);
  });

  test('U9: 0-mutant file listed with zero counts', () {
    registerFiles();
    writeJsonReport(
      out.path,
      data,
      system,
      scopedFiles: const ['a.dart', 'empty.dart', 'zero.dart'],
    );
    final doc = jsonDecode(
      File('${out.path}/mutation-test-report.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final files = (doc['files'] as List).cast<Map<String, dynamic>>();
    final zero = files.firstWhere(
      (f) => f['path'] == 'zero.dart',
      orElse: () => <String, dynamic>{},
    );
    expect(zero['total'], 0, reason: '0-mutant files must be listed');
    final empty = files.firstWhere((f) => f['path'] == 'empty.dart');
    expect(empty['total'], 0);
  });

  test('U10: mutant entries carry structured fields in order', () {
    registerFiles();
    final mutation = Mutation(0, RegExp('1'), id: 'rule-one');
    final line = mutatedLine(1, 'int a = 1;\n', mutation);
    data.addUndetectedMutation('a.dart', line);
    writeJsonReport(out.path, data, system);
    final doc = jsonDecode(
      File('${out.path}/mutation-test-report.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final mutants = (doc['mutants'] as List).cast<Map<String, dynamic>>();
    expect(mutants.length, 1);
    final m = mutants.first;
    expect(m['file'], 'a.dart');
    expect(m['line'], 1);
    expect(m['ruleId'], 'rule-one');
    expect(m['status'], 'undetected');
    expect(m['original'], 'int a = 1;\n');
    expect(m.containsKey('elapsedMs'), isTrue);
  });

  test('U11: shard metadata when set, null otherwise', () {
    registerFiles();
    writeJsonReport(out.path, data, system, shard: const Shard(2, 4));
    final doc = jsonDecode(
      File('${out.path}/mutation-test-report.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect((doc['shard'] as Map)['index'], 2);
    expect((doc['shard'] as Map)['total'], 4);

    writeJsonReport('${out.path}/second', data, system);
    final doc2 = jsonDecode(
      File('${out.path}/second/mutation-test-report.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(doc2['shard'], isNull);
  });

  test('U10b: mutant ids follow discovery order, not status buckets', () {
    registerFiles();
    final mutation = Mutation(0, RegExp('1'));
    // Discovered first (earlier line) but ends up in the second status bucket;
    // discovered second but ends up detected.
    data.addUndetectedMutation(
      'a.dart',
      mutatedLine(1, 'int a = 1;\n', mutation),
    );
    data.addDetectedMutation(
      'a.dart',
      mutatedLine(2, 'int a = 1;\n', mutation),
    );
    writeJsonReport(out.path, data, system);
    final doc = jsonDecode(
      File('${out.path}/mutation-test-report.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final mutants = (doc['mutants'] as List).cast<Map<String, dynamic>>();
    expect(mutants.map((m) => m['line']), [1, 2]);
    expect(mutants.map((m) => m['id']), [0, 1]);
    expect(mutants.map((m) => m['status']), ['undetected', 'detected']);
  });

  Map<String, dynamic> readReport() {
    return jsonDecode(
      File('${out.path}/mutation-test-report.json').readAsStringSync(),
    ) as Map<String, dynamic>;
  }

  test('U16: 0-mutant report has killRate 1.0 and summary.success true', () {
    registerFiles();
    writeJsonReport(out.path, data, system);
    final summary = readReport()['summary'] as Map<String, dynamic>;
    expect(summary['killRate'], 1.0);
    expect(summary['success'], isTrue);
  });

  test('U17: detected mutant emits killingTest and lineEnd', () {
    registerFiles();
    final mutation = Mutation(0, RegExp('1'));
    final line = mutatedLine(1, 'int a = 1;\n', mutation);
    line.killingTest = 'my killer';
    data.addDetectedMutation('a.dart', line);
    writeJsonReport(out.path, data, system);
    final mutants = (readReport()['mutants'] as List)
        .cast<Map<String, dynamic>>();
    final m = mutants.single;
    expect(m['killingTest'], 'my killer');
    expect(m['lineEnd'], 1);
  });

  test(
    'U18: bailTriggered preserves unvisited planned files with zero counts',
    () {
      registerFiles();
      data.bailTriggered = true;
      writeJsonReport(
        out.path,
        data,
        system,
        scopedFiles: const ['a.dart', 'empty.dart', 'zero.dart'],
      );
      final doc = readReport();
      expect((doc['summary'] as Map<String, dynamic>)['bailTriggered'], isTrue);
      final files = (doc['files'] as List).cast<Map<String, dynamic>>();
      final zero = files.firstWhere((f) => f['path'] == 'zero.dart');
      expect(zero['total'], 0);
      expect(zero['detected'], 0);
    },
  );

  test('U19: deterministic JSON is byte-identical and carries the new summary '
      'fields', () {
    registerFiles();
    final mutation = Mutation(0, RegExp('1'));
    data.addDetectedMutation(
      'a.dart',
      mutatedLine(1, 'int a = 1;\n', mutation),
    );
    String build() => createJsonReport(data, deterministic: true);
    final first = build();
    final second = build();
    expect(first, second);
    for (final key in [
      '"killRate"',
      '"rating"',
      '"success"',
      '"bailTriggered"',
      '"killingTest"',
      '"lineEnd"',
    ]) {
      expect(first, contains(key), reason: 'missing $key');
    }
  });

  test('format enum contains JSON', () {
    expect(ReportFormat.values.contains(ReportFormat.JSON), isTrue);
  });
}
