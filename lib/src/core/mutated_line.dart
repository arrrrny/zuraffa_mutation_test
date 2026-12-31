// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/file_mutation_index.dart';
import 'package:zuraffa_mutation_test/src/core/mutation_rule.dart';
import 'package:zuraffa_mutation_test/src/reports/string_helpers.dart';

/// A mutation data structure with Information about a mutated line.
class MutatedLine {
  /// line number in the source
  final int line;

  /// last line number in the source touched by the mutation
  ///
  /// Equal to [line] when the mutation is contained in a single line.
  final int lineEnd;

  /// start position of the mutation in the original line
  late final int start;

  /// end position of the mutated code in the original line
  late final int end;

  /// original line of code
  final String original;

  /// mutated line of code
  final String mutated;

  final Mutation mutation;

  /// The time needed to perform and verify this mutation
  Duration elapsed = Duration();

  /// The test that detected this mutation, when the early termination
  /// observed a failing test event.
  String? killingTest;

  /// the order in the list of replacements for this rule
  int replacementIndex = 0;

  MutatedLine(
    this.line,
    int first,
    int last,
    this.original,
    this.mutated,
    this.mutation, {
    int? endLine,
  }) : lineEnd = endLine != null && endLine > line ? endLine : line {
    /// make wrong states impossible to represent
    start = first >= 0 ? first : 0;
    end = last <= original.length ? last : original.length;
  }

  /// Pretty formatting
  String toMarkdown() {
    final rv = StringBuffer('Line $line:<br>\n');
    rv.write(_formatRemoved(true));
    rv.write(_formatAdded(true));
    return rv.toString();
  }

  /// Pretty formatting
  String toHTML() {
    final rv = StringBuffer('Line $line:<br>\n');
    rv.write(_formatRemoved(false));
    rv.write(_formatAdded(false));
    return rv.toString();
  }

  String _formatRemoved(bool escape) {
    final rv = StringBuffer(
      '&nbsp;&nbsp;&nbsp;&nbsp;<span style="background-color: rgb(255, 200, 200);">',
    );
    rv.write('- ${_escapeChars(original.substring(0, start), escape)}');
    rv.write('<span style="background-color: rgb(255, 50, 50);">');
    rv.write(_escapeChars(original.substring(start, end), escape));
    rv.write('</span>');
    rv.write(_escapeChars(original.substring(end), escape));
    rv.write('</span><br>\n');
    return rv.toString();
  }

  String _formatAdded(bool escape) {
    final (prefix, changed, suffix) = _sliceAdded();
    final rv = StringBuffer(
      '&nbsp;&nbsp;&nbsp;&nbsp;<span style="background-color: rgb(200, 255, 200);">',
    );
    rv.write('+ ${_escapeChars(prefix, escape)}');
    rv.write('<span style="background-color: rgb(50, 255, 50);">');
    rv.write(_escapeChars(changed, escape));
    rv.write('</span>');
    rv.write(_escapeChars(suffix, escape));
    rv.write('</span><br>\n');
    return rv.toString();
  }

  /// Formats the modified code for the Html reporting.
  String formatMutatedCodeToHTML() {
    final (prefix, changed, suffix) = _sliceAdded();
    final rv = StringBuffer('<span class="addedLine">');
    rv.write('+ ${escapeCharsForHtml(prefix)}');
    rv.write('<span class="changedTokens">');
    rv.write(escapeCharsForHtml(changed));
    rv.write('</span>');
    rv.write(escapeCharsForHtml(suffix));
    rv.write('</span>');
    return rv.toString();
  }

  /// Slices [mutated] into the unchanged prefix, the highlighted changed
  /// span, and the unchanged suffix for the added line of a diff. The span
  /// start is the mutation start unless it falls beyond the mutated text;
  /// the end is the original mutation end shifted by the length delta and
  /// falls back to the start whenever that lands outside the text.
  (String, String, String) _sliceAdded() {
    final begin = start < mutated.length ? start : 0;
    var mutationEnd = end + mutated.length - original.length;
    if (mutationEnd < begin || mutationEnd > mutated.length) {
      mutationEnd = begin;
    }
    return (
      mutated.substring(0, begin),
      mutated.substring(begin, mutationEnd),
      mutated.substring(mutationEnd),
    );
  }

  String _escapeChars(String text, bool doIt) {
    if (doIt) {
      return convertToMarkdown(text);
    }
    return escapeCharsForHtml(text).replaceAll('"', '&quot;');
  }

  @override
  String toString() {
    return '$line: "${mutated.trim()}"';
  }
}

/// Creates a new mutated line.
/// Finds the line in the source file and extracts
/// the original and mutated code.
MutatedLine createMutatedLine(
  int absoluteStart,
  int absoluteEnd,
  String original,
  String mutated,
  Mutation mutation, {
  LineIndex? lineIndex,
}) {
  if (absoluteStart < 0) {
    absoluteStart = 0;
  }
  if (absoluteStart > original.length) {
    absoluteStart = original.length;
  }
  if (absoluteStart > absoluteEnd) {
    absoluteEnd = absoluteStart;
  }
  if (absoluteEnd > original.length) {
    absoluteEnd = original.length;
  }
  final index = lineIndex ?? LineIndex(original);
  var line = index.lineAt(absoluteStart);
  final lineStart = index.lineStart(absoluteStart);
  final lineEnd = index.lineEnd(absoluteEnd);
  // this may be false if the mutation matches the newline character and starts there.
  final mutationStart = lineStart <= absoluteStart
      ? absoluteStart - lineStart
      : 0;
  // if the mutation begin is on the newline character, we want to add one to the line number
  if (absoluteStart + 1 == lineStart) {
    line += 1;
  }
  final mutationEndInOriginal = absoluteEnd - lineStart;
  // correct the end position in case the length changed.
  final mutationEnd =
      mutationEndInOriginal - (original.length - mutated.length);
  final lineEndMutated = findEndOfLineFromPosition(
    mutated,
    lineStart + mutationEnd,
  );
  // the last character actually covered by the mutation decides the end line;
  // an empty match stays on its start line.
  final endLine = absoluteEnd > absoluteStart
      ? index.lineAt(absoluteEnd - 1)
      : line;
  return MutatedLine(
    line,
    mutationStart,
    mutationEndInOriginal,
    original.substring(lineStart, lineEnd),
    mutated.substring(lineStart, lineEndMutated),
    mutation,
    endLine: endLine,
  );
}
