// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license
import 'package:zuraffa_mutation_test/src/core/errors.dart';

/// Abstract class for all replacements.
abstract class Replacement {
  /// Replaces the [match] in [text] and returns a copy.
  String replace(String text, Match match);
}

/// Implements a literal text replacement.
class LiteralReplacement extends Replacement {
  final String _text;
  LiteralReplacement(this._text);

  /// Replaces the [match] in [text] and returns a copy.
  /// The text of the match is removed and replaced by the contents of this class.
  @override
  String replace(String text, Match match) {
    return text.substring(0, match.start) + _text + text.substring(match.end);
  }
}

/// Just a simple data structure
class RegexGroup {
  int start;
  int end;
  int index;
  RegexGroup(this.start, this.end, this.index);
}

/// Implements a text replacement that will also replace the tokens $1, $2, $3, ... with the groups found in the regular expression match.
class RegexReplacement extends Replacement {
  String _text;
  final List<RegexGroup> _groups = [];
  RegexReplacement(this._text) {
    _findGroups();
    _removeEscapeSequences();
    _validate();
  }

  /// Validates that the replacements were all ok.
  void _validate() {
    var lastEnd = 0;
    for (final grp in _groups) {
      if (lastEnd > grp.start) {
        throw MutationError(
          'Internal error - there should never be overlapping replacement groups! Group: index ${grp.index} in [${grp.start},${grp.end}] overlaps $lastEnd',
        );
      }
      if (!(grp.start < _text.length && grp.end <= _text.length)) {
        throw MutationError(
          'Internal error - group outside string! Group: index ${grp.index} in [${grp.start},${grp.end}] outside of ${_text.length}',
        );
      }
      lastEnd = grp.end;
    }
  }

  /// Getter
  String get text => _text;

  /// Higher order function that searches for matches of [reg] in text and calls [functor] with each match.
  /// [functor] returns the replacement for the match; every group after the match
  /// shifts left by the net length change, so tokens stay aligned when a match
  /// shrinks the text by more than one character (backslash runs of 3+).
  void _processText(RegExp reg, String Function(Match) functor) {
    var index = 0;
    var found = true;
    while (found && index < _text.length) {
      found = false;
      for (final m in reg.allMatches(_text, index)) {
        final replacement = functor(m);
        final reduction = (m.end - m.start) - replacement.length;
        _text =
            '${_text.substring(0, m.start)}$replacement${_text.substring(m.end)}';
        _leftShiftGroupsAfter(m.start, reduction);
        index = m.start + replacement.length;
        found = true;
        break;
      }
    }
  }

  /// Removes all escape sequences from the pattern string and shifts the groups accordingly.
  void _removeEscapeSequences() {
    _processText(RegExp(r'([\\]|[\\][\\])[$]([0-9]+)'), (Match m) {
      if (m.group(1) == r'\\') {
        // A doubled backslash is a literal backslash; keep it and the literal $N.
        return '\\\$${m.group(2)}';
      }
      // A single backslash unescapes the dollar: $N becomes a group reference.
      return '\$${m.group(2)}';
    });

    _processText(RegExp(r'([\\]+)([tnr])'), (Match m) {
      final slashes = m.group(1)!;
      final code = m.group(2)!;
      final run = slashes.length;
      if (run.isEven) {
        // Even run: every pair is a literal backslash; the letter stays literal.
        return '${List.filled(run ~/ 2, r'\').join()}$code';
      }
      // Odd run: the last backslash escapes the letter.
      final String escape;
      if (code == 'n') {
        escape = '\n';
      } else if (code == 't') {
        escape = '\t';
      } else if (code == 'r') {
        escape = '\r';
      } else {
        throw MutationError('Internal error - no matching whitespace!');
      }
      return '${List.filled((run - 1) ~/ 2, r'\').join()}$escape';
    });
  }

  /// Finds the positions and indices of the groups in the given replacement pattern.
  ///
  /// Every `$<digits>` token is a group reference unless it is escaped. Only a
  /// single backslash directly before the dollar escapes it; a longer run is a
  /// literal backslash (or several) in front of a real reference, because
  /// `_removeEscapeSequences` halves every `\` pair. Scanning the token itself
  /// — instead of a pattern that also consumes the preceding character — keeps
  /// adjacent tokens such as `$1$2` from hiding the second one behind the
  /// first match.
  void _findGroups() {
    final pattern = RegExp(r'[$]([0-9]+)');
    for (final m in pattern.allMatches(_text)) {
      var slashes = 0;
      for (var i = m.start - 1; i >= 0 && _text.codeUnitAt(i) == 0x5C; i--) {
        slashes++;
      }
      if (slashes == 1) {
        continue;
      }
      final grp = m.group(1);
      if (grp == null) {
        throw MutationError(
          'Internal error - matched group without number. This should not happen!',
        );
      }
      _groups.add(RegexGroup(m.start, m.end, int.parse(grp)));
    }
  }

  /// Shifts all groups after [position] by [shift] indices to the left.
  void _leftShiftGroupsAfter(int position, int shift) {
    for (final grp in _groups) {
      if (grp.start <= position && position < grp.end) {
        throw MutationError(
          'Internal error - groups should not be modified! $position is in [${grp.start}, ${grp.end}]',
        );
      }
      if (grp.start > position) {
        grp.start -= shift;
        grp.end -= shift;
      }
    }
  }

  /// Replaces the [match] in [text] and returns a copy.
  /// The text of the match is removed and replaced by the contents of this class.
  /// All tokens of type $[0-9]+ will be replaced with the matching groups unless
  /// the dollar sign was escaped.
  @override
  String replace(String text, Match match) {
    var tmp = _text;
    var shift = 0;
    try {
      for (final grp in _groups) {
        final repl = match.group(grp.index);

        if (repl == null) {
          throw MutationError(
            'RegEx mutation "$_text" requires groups! ${grp.index} not present!',
          );
        }
        tmp =
            tmp.substring(0, grp.start + shift) +
            repl +
            tmp.substring(grp.end + shift);
        shift += repl.length - (grp.end - grp.start);
      }
    } catch (e) {
      throw MutationError(
        'RegEx mutation "$_text" requires groups! Pattern only has ${match.groupCount} groups!  ${e.toString()}',
      );
    }
    return text.substring(0, match.start) + tmp + text.substring(match.end);
  }
}
