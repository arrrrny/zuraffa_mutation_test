// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart';

import 'package:zuraffa_mutation_test/src/core/errors.dart';

/// Coverage data for a file
class FileCoverage {
  String filename;
  Map<int, int> coverage;

  FileCoverage(this.filename) : coverage = {};

  /// Checks if every instrumented line in between start and end is not covered.
  ///
  /// Returns true if at least one line in the range was instrumented and
  /// none of the instrumented lines were covered by tests. A range without
  /// any instrumented line returns false (fail closed).
  bool isUncovered(int start, int end) {
    var instrumented = 0;
    var uncoveredCount = 0;
    for (int line = start; line <= end; ++line) {
      if (coverage.containsKey(line)) {
        instrumented += 1;
        if (coverage[line] == 0) {
          uncoveredCount += 1;
        }
      }
    }
    if (instrumented == 0) {
      return false;
    }
    return uncoveredCount == instrumented;
  }

  /// Returns true if a [line] is instrumented and executed
  bool lineIsCovered(int line) {
    return lineIsInstrumented(line) && coverage[line]! > 0;
  }

  /// Returns true if a [line] is instrumented
  bool lineIsInstrumented(int line) {
    return coverage.containsKey(line);
  }
}

/// This class holds the line coverage information for each source code file
/// of the project that is tested via mutation testing. In case a file is present
/// in this database, the mutation will only be tested if the lines are covered
/// in test suites.
class ProjectLineCoverage {
  Map<String, FileCoverage> coveredFiles;
  final String? _projectRoot;

  /// searches the path for a file, or
  /// checks if there is a file path ending with "path" (relative path)
  FileCoverage? getFileOrNull(String path) {
    if (coveredFiles.containsKey(path)) {
      return coveredFiles[path];
    }
    final absPath = _projectRoot == null
        ? canonicalize(path)
        : Context(current: _projectRoot).canonicalize(path);
    if (coveredFiles.containsKey(absPath)) {
      return coveredFiles[absPath];
    }
    return null;
  }

  /// Checks if the lines in [file] are covered by tests. This method should be used
  /// to determine if a mutation has to be tested.
  ///
  /// Returns true if there is no coverage information for the given file.
  bool isCoveredByTests(String file, int lineStart, [int lineEnd = -1]) {
    final info = getFileOrNull(file);
    if (info != null) {
      // lineEnd < 0 means "single line": treat the range as [lineStart, lineStart].
      final end = lineEnd < lineStart ? lineStart : lineEnd;
      final rv = info.isUncovered(lineStart, end);
      return !rv;
    }
    return true;
  }

  /// Checks if the [line] in [file] is instrumented and covered.
  bool lineIsCovered(String file, int line) {
    final info = getFileOrNull(file);
    if (info != null) {
      return info.lineIsCovered(line);
    }
    return false;
  }

  /// Checks if the [line] in [file] is instrumented.
  bool lineIsInstrumented(String file, int line) {
    final info = getFileOrNull(file);
    if (info != null) {
      return info.lineIsInstrumented(line);
    }
    return false;
  }

  ProjectLineCoverage() : coveredFiles = {}, _projectRoot = null;

  /// Creates the class by parsing a given string with the lcov file contents.
  ///
  /// Relative `SF:` paths resolve against [projectRoot] when given, so a run
  /// whose working directory differs from the project root still matches the
  /// scanned absolute paths — resolving against `Directory.current` instead
  /// fails open and skips uncovered mutants (E3).
  ProjectLineCoverage.fromLCOV(String lcov, {String? projectRoot})
    : coveredFiles = {},
      _projectRoot = projectRoot {
    final pathContext = Context(current: projectRoot ?? Directory.current.path);
    const splitter = LineSplitter();
    bool recordStarted = false;
    int lineCounter = 0;
    String file = '';
    FileCoverage? fileData;
    for (final line in splitter.convert(lcov)) {
      lineCounter++;
      if (line.startsWith('SF:')) {
        if (recordStarted) {
          throw MutationError(
            'Expected end of record in line $lineCounter instead of starting a new record!',
          );
        }
        recordStarted = true;
        file = line.substring(3);
        final canonPath = pathContext.canonicalize(file);
        fileData = coveredFiles.putIfAbsent(
          canonPath,
          () => FileCoverage(file),
        );
      }
      if (line.startsWith('DA:')) {
        if (!recordStarted || fileData == null) {
          throw MutationError(
            'Unexpected data record in line $lineCounter: no record started!',
          );
        }
        final array = line.substring(3).split(',');
        try {
          final lineNumber = int.parse(array[0]);
          final hits = int.parse(array[1]);
          if (fileData.coverage.containsKey(lineNumber)) {
            fileData.coverage[lineNumber] =
                fileData.coverage[lineNumber]! + hits;
          } else {
            fileData.coverage.putIfAbsent(lineNumber, () => hits);
          }
        } catch (e) {
          throw MutationError(
            'Wrong format for a data record in line $lineCounter. Expected: DA:<line>,<hits> - got "$line".\nFailed with error: $e',
          );
        }
      }
      if (line == 'end_of_record') {
        if (!recordStarted) {
          throw MutationError('Unexpected end of record in line $lineCounter!');
        }
        recordStarted = false;
        fileData = null;
      }
    }
  }
}
