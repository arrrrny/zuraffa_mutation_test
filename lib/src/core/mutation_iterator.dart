// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/file_mutation_index.dart';
import 'package:zuraffa_mutation_test/src/core/mutated_line.dart';
import 'package:zuraffa_mutation_test/src/core/mutation_rule.dart';
import 'package:zuraffa_mutation_test/src/core/range.dart';

/// Iterator for all mutations in a given text.
class MutationIterator implements Iterator<MutatedCode> {
  MutationIterator(
    this.mutation,
    this.text,
    this.whitelist,
    this.exclusions, {
    FileMutationIndex? index,
  }) : _matches = mutation.pattern.allMatches(text).iterator,
       _mutationIndex = index,
       _lineIndex = index?.lineIndex ?? LineIndex(text);

  final Mutation mutation;
  final String text;
  final List<Range> whitelist;
  final List<Range> exclusions;
  final FileMutationIndex? _mutationIndex;
  final LineIndex _lineIndex;
  int _index = 0;
  bool _initialized = false;

  MutatedCode _current = MutatedCode(
    '',
    MutatedLine(0, 0, 0, '', '', Mutation(0, '')),
  );
  final Iterator<Match> _matches;

  @override
  MutatedCode get current => _current;

  @override
  bool moveNext() {
    if (_index >= mutation.replacements.length || !_initialized) {
      var advance = true;
      _index = 0;
      while (advance) {
        if (_matches.moveNext()) {
          if (!isDegenerateNewlineMatch(text, _matches.current) &&
              _isPositionOk(
                whitelist,
                exclusions,
                text,
                _matches.current,
                _mutationIndex,
              )) {
            advance = false;
            _initialized = true;
          }
        } else {
          return false;
        }
      }
    }
    final mutatedText = mutation.replacements[_index].replace(
      text,
      _matches.current,
    );

    final line = createMutatedLine(
      _matches.current.start,
      _matches.current.end,
      text,
      mutatedText,
      mutation,
      lineIndex: _lineIndex,
    );
    line.replacementIndex = _index;
    _current = MutatedCode(
      mutatedText,
      line,
      start: _matches.current.start,
      end: _matches.current.end,
      match: _matches.current,
    );

    _index += 1;
    return true;
  }
}

/// Wrapper to allow iteration
class IterableMutation extends Iterable<MutatedCode> {
  IterableMutation(this._itr);

  final Iterator<MutatedCode> _itr;

  @override
  Iterator<MutatedCode> get iterator => _itr;
}

/// Wrapper for the return value of the iterator.
class MutatedCode {
  /// The full content of the mutated file
  final String text;

  /// Information about the mutated line.
  MutatedLine line;

  /// Start offset of the mutation in the original text.
  final int start;

  /// End offset of the mutation in the original text.
  final int end;

  /// The match that produced this mutation when it came from
  /// [MutationIterator]. Carries enough to replay the mutant - replacement
  /// groups included - without rescanning the text.
  final Match? match;

  MutatedCode(this.text, this.line, {this.start = 0, this.end = 0, this.match});
}

/// True for a zero-width match positioned on a newline: no code is mutated
/// and the line mapping cannot represent it, so discovery skips it.
bool isDegenerateNewlineMatch(String text, Match match) {
  return match.start == match.end &&
      text.length > match.start &&
      text[match.start] == '\n';
}

/// Counts every mutant [mutation] produces in [text] without materializing
/// the mutated texts - the fast path for dry counting. Parity with
/// [MutationIterator] is exact: same zero-width skip, same position checks,
/// and each accepted match yields one mutant per replacement.
int countMutationsFor(
  Mutation mutation,
  String text,
  List<Range> whitelist,
  List<Range> exclusions, {
  FileMutationIndex? index,
}) {
  var count = 0;
  for (final match in mutation.pattern.allMatches(text)) {
    if (isDegenerateNewlineMatch(text, match)) {
      continue;
    }
    if (_isPositionOk(whitelist, exclusions, text, match, index)) {
      count += mutation.replacements.length;
    }
  }
  return count;
}

/// Checks if a [position] in [text] is inside the whitelists or if it is excluded.
///
/// With a precomputed [index] the answer is a pair of binary searches over the
/// file's intervals; otherwise every range is scanned for every position.
bool _isPositionOk(
  List<Range> whitelist,
  List<Range> exclusions,
  String text,
  Match position, [
  FileMutationIndex? index,
]) {
  if (index != null) {
    return index.positionOk(position.start, position.end);
  }
  final whitelisted =
      whitelist.isEmpty ||
      (_isInRange(whitelist, text, position.start) &&
          _isInRange(whitelist, text, position.end));
  final blacklisted = FileMutationIndex.exclusionsOverlap(
    exclusions,
    text,
    position.start,
    position.end,
  );
  return whitelisted && !blacklisted;
}

/// Checks if a [position] in [text] is inside one of the ranges defined by [ranges].
bool _isInRange(List<Range> ranges, String text, int position) {
  for (final ex in ranges) {
    if (ex.isInRange(text, position)) {
      return true;
    }
  }
  return false;
}
