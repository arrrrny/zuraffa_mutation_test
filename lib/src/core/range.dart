// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license
import 'package:zuraffa_mutation_test/src/reports/string_helpers.dart';

/// A range in the source files.
sealed class Range {
  /// Checks if [position] in [text] is inside an exclusion range
  /// defined by the start and end token in this instance.
  bool isInRange(String text, int position);
}

/// A range in the source file delimited by tokens.
final class TokenRange extends Range {
  final String startToken;
  final String endToken;

  TokenRange(this.startToken, this.endToken);

  /// Checks if [position] in [text] is inside an exclusion range
  /// defined by the start and end token in this instance.
  @override
  bool isInRange(String text, int position) {
    final start = findFirstTokenBeforePosition(text, position, startToken);
    if (start < 0) {
      return false;
    }
    final shiftEnd = endToken.length;
    final end = findFirstTokenAfterPosition(text, start + 1, endToken);
    if (end < 0 || start >= end) {
      // check if the start of the new position might be the end token of previous range
      // it may be better to search exclusion zones from start of file ...
      if (start == position &&
          position > 0 &&
          endToken.isNotEmpty &&
          isInRange(text, position - 1)) {
        return true;
      }
      return false;
    }
    return start <= position && position < end + shiftEnd;
  }
}

/// A range in the source file delimited by line numbers.
final class LineRange extends Range {
  final int start;
  final int end;

  LineRange(this.start, this.end);

  /// Checks if [position] in [text] is inside an exclusion range
  /// defined by the start and end token in this instance.
  @override
  bool isInRange(String text, int position) {
    final line = findLineFromPosition(text, position);
    return start <= line && line <= end;
  }
}

/// A range in the source file defined by a regex (anything matching the regex is excluded).
final class RegexRange extends Range {
  final RegExp pattern;

  RegexRange(this.pattern);

  /// Checks if [position] in [text] is inside an exclusion range
  /// defined by the start and end token in this instance.
  @override
  bool isInRange(String text, int position) {
    for (final m in pattern.allMatches(text)) {
      if (m.start <= position && position < m.end) {
        return true;
      }
    }
    return false;
  }
}

/// A half-open char range `[start, end)` in the source text.
///
/// Used for exclusions computed precisely (for example the string literal
/// ranges the AST reports), so a text rule never mutates inside them.
final class CharRange extends Range {
  final int start;
  final int end;

  CharRange(this.start, this.end);

  /// Checks if [position] in [text] is inside this char range.
  @override
  bool isInRange(String text, int position) =>
      start <= position && position < end;
}
