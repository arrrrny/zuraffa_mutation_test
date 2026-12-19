// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:convert';

import 'package:mutation_test/src/core/shard.dart';
import 'package:mutation_test/src/core/system_interactions.dart';
import 'package:mutation_test/src/reports/report_data.dart';
import 'package:mutation_test/src/version.dart';

const int _jsonSchemaVersion = 1;

/// Writes the JSON report in directory [outPath].
/// The report will be named "mutation-test-report.json".
///
/// [scopedFiles] lists every file in mutation scope - files without any
/// mutation are listed with zero counts. [shard] carries the shard metadata
/// when the run is sharded.
void writeJsonReport(String outPath, ReportData data, SystemInteractions system,
    {List<String> scopedFiles = const [],
    Shard? shard,
    bool deterministic = false}) {
  final contents = createJsonReport(data,
      scopedFiles: scopedFiles, shard: shard, deterministic: deterministic);
  system.createPathsAndWriteFile(
      '$outPath/mutation-test-report.json', contents);
}

/// Creates the JSON report document for [data].
///
/// When [deterministic] is true, elapsed times are zeroed so identical
/// inputs produce byte-identical output.
String createJsonReport(ReportData data,
    {List<String> scopedFiles = const [],
    Shard? shard,
    bool deterministic = false}) {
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
    for (final statused in [
      (results.detectedMutations, 'detected'),
      (results.undetectedMutations, 'undetected'),
      (results.timeoutMutations, 'timeout'),
      (results.notCoveredByTests, 'notCovered'),
    ]) {
      for (final line in statused.$1) {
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
          'status': statused.$2,
          'elapsedMs': deterministic ? 0 : line.elapsed.inMilliseconds,
        });
      }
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
            'totalInScope': total,
          },
    'summary': {
      'total': total,
      'detected': detected,
      'undetected': undetected,
      'timeout': timeouts,
      'notCovered': notCovered,
      'killRate': total > 0 ? detected / total : 0.0,
    },
    'files': files,
    'mutants': mutants,
  };
  return const JsonEncoder.withIndent('  ').convert(doc);
}
