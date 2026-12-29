// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:convert';

import 'package:zuraffa_mutation_test/src/core/mutated_line.dart';
import 'package:zuraffa_mutation_test/src/core/shard.dart';
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';
import 'package:zuraffa_mutation_test/src/reports/report_data.dart';
import 'package:zuraffa_mutation_test/src/version.dart';

const int _jsonSchemaVersion = 1;

/// Writes the JSON report in directory [outPath].
/// The report will be named "mutation-test-report.json".
///
/// [scopedFiles] lists every file in mutation scope - files without any
/// mutation are listed with zero counts. [shard] carries the shard metadata
/// when the run is sharded; [planTotal] is the size of the whole mutant plan
/// (defaults to this run's mutant count).
void writeJsonReport(
  String outPath,
  ReportData data,
  SystemInteractions system, {
  List<String> scopedFiles = const [],
  Shard? shard,
  bool deterministic = false,
  int? planTotal,
}) {
  final contents = createJsonReport(
    data,
    scopedFiles: scopedFiles,
    shard: shard,
    deterministic: deterministic,
    planTotal: planTotal,
  );
  system.createPathsAndWriteFile(
    '$outPath/mutation-test-report.json',
    contents,
  );
}

/// Creates the JSON report document for [data].
///
/// When [deterministic] is true, elapsed times are zeroed so identical
/// inputs produce byte-identical output.
///
/// Mutants are emitted in discovery order (id ascending), so a mutant's `id`
/// stays stable when its status changes between runs. [planTotal] is the
/// number of mutants in the whole plan; it fills `shard.totalInScope`.
String createJsonReport(
  ReportData data, {
  List<String> scopedFiles = const [],
  Shard? shard,
  bool deterministic = false,
  int? planTotal,
}) {
  final files = <Map<String, dynamic>>[];
  final paths = <String>{...data.testedFiles.keys, ...scopedFiles}.toList()
    ..sort();
  for (final path in paths) {
    final results = data.testedFiles[path];
    files.add({
      'path': path,
      'total': results?.mutationCount ?? 0,
      'detected': results?.detectedCount ?? 0,
      'undetected': results?.undetectedCount ?? 0,
      'timeout': results?.timeoutCount ?? 0,
      'notCovered': results?.notCoveredCount ?? 0,
    });
  }

  final mutants = <Map<String, dynamic>>[];
  var id = 0;
  for (final path in paths) {
    final results = data.testedFiles[path];
    if (results == null) {
      continue;
    }
    // Discovery order is rule-major: a rule's matches in text order, then
    // each replacement of a match. Sorting by that key keeps `id` independent
    // of the status a mutant ended up with.
    final entries =
        <(MutatedLine, String)>[
          for (final line in results.detectedMutations) (line, 'detected'),
          for (final line in results.undetectedMutations) (line, 'undetected'),
          for (final line in results.timeoutMutations) (line, 'timeout'),
          for (final line in results.notCoveredByTests) (line, 'notCovered'),
        ]..sort((a, b) {
          final byRule = a.$1.mutation.index.compareTo(b.$1.mutation.index);
          if (byRule != 0) {
            return byRule;
          }
          final byLine = a.$1.line.compareTo(b.$1.line);
          if (byLine != 0) {
            return byLine;
          }
          final byStart = a.$1.start.compareTo(b.$1.start);
          if (byStart != 0) {
            return byStart;
          }
          return a.$1.replacementIndex.compareTo(b.$1.replacementIndex);
        });
    for (final (line, status) in entries) {
      mutants.add({
        'id': id++,
        'file': path,
        'line': line.line,
        'startOffset': line.start,
        'endOffset': line.end,
        'ruleId': line.mutation.xUnitId,
        'replacementIndex': line.replacementIndex,
        'original': line.original,
        'mutated': line.mutated,
        'status': status,
        'lineEnd': line.lineEnd,
        'killingTest': line.killingTest,
        'elapsedMs': deterministic ? 0 : line.elapsed.inMilliseconds,
      });
    }
  }

  var total = 0;
  var detected = 0;
  var undetected = 0;
  var timeouts = 0;
  var notCovered = 0;
  for (final results in data.testedFiles.values) {
    total += results.mutationCount;
    detected += results.detectedCount;
    undetected += results.undetectedCount;
    timeouts += results.timeoutCount;
    notCovered += results.notCoveredCount;
  }
  final doc = <String, dynamic>{
    'schemaVersion': _jsonSchemaVersion,
    'toolVersion': mutationTestVersion(),
    'shard': shard == null
        ? null
        : {
            'index': shard.index,
            'total': shard.total,
            'mutantsInShard': mutants.length,
            'totalInScope': planTotal ?? total,
          },
    'summary': {
      'total': total,
      'detected': detected,
      'undetected': undetected,
      'timeout': timeouts,
      'notCovered': notCovered,
      'killRate': total > 0 ? detected / total : 1.0,
      'rating': data.rating,
      'success': data.success,
      'bailTriggered': data.bailTriggered,
    },
    'files': files,
    'mutants': mutants,
  };
  return const JsonEncoder.withIndent('  ').convert(doc);
}
