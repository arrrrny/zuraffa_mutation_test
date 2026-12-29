// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/range.dart';
import 'package:zuraffa_mutation_test/src/reports/string_helpers.dart';

/// Precomputed newline-offset lookup for a single file text.
///
/// Line numbering matches [findLineFromPosition]: indexing starts at 1 and
/// the first line begins at offset 0.
class LineIndex {
  final List<int> _lineStarts;
  final int _textLength;

  LineIndex(String text)
    : _lineStarts = _buildLineStarts(text),
      _textLength = text.length;

  static List<int> _buildLineStarts(String text) {
    final starts = <int>[0];
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0A) {
        starts.add(i + 1);
      }
    }
    return starts;
  }

  /// The 1-based line number containing [offset].
  int lineAt(int offset) {
    var lo = 0;
    var hi = _lineStarts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_lineStarts[mid] <= offset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo + 1;
  }

  /// The start offset of the line at [offset], matching
  /// [findBeginOfLineFromPosition]: an offset on a newline character belongs
  /// to the following line.
  int lineStart(int offset) {
    final line = lineAt(offset);
    if (line < _lineStarts.length && _lineStarts[line] == offset + 1) {
      return offset + 1;
    }
    return _lineStarts[line - 1];
  }

  /// The end offset of the line containing [offset]: the index of its
  /// newline, or the text length for the last line.
  int lineEnd(int offset) {
    final line = lineAt(offset);
    return line < _lineStarts.length ? _lineStarts[line] - 1 : _textLength;
  }
}

/// One sorted, merged set of `[start, end)` intervals for a single [Range].
class _Intervals {
  final List<int> starts;
  final List<int> ends;

  _Intervals._(this.starts, this.ends);

  bool contains(int position) {
    var lo = 0;
    var hi = starts.length - 1;
    var result = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (starts[mid] <= position) {
        result = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    if (result < 0) {
      return false;
    }
    return position < ends[result];
  }

  /// True when [start, end) overlaps any interval in this merged set.
  ///
  /// Assumes [starts]/[ends] are sorted with ascending, merged ends (true
  /// because `_fromMatches`/`_mergeStarts` merge overlapping intervals).
  /// Binary-searches the leftmost interval with `ends[mid] > start` and
  /// checks whether it begins before [end].
  bool overlaps(int start, int end) {
    if (starts.isEmpty) return false;
    if (end <= start) return contains(start);
    var lo = 0;
    var hi = starts.length - 1;
    var candidate = starts.length;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (ends[mid] > start) {
        candidate = mid;
        hi = mid - 1;
      } else {
        lo = mid + 1;
      }
    }
    return candidate < starts.length && starts[candidate] < end;
  }
}

/// Precomputed exclusion and whitelist matching for one file text.
///
/// Every [Range] is evaluated exactly once against the text at construction
/// time; afterwards `positionOk` answers membership with binary searches, so
/// mutation discovery is `O(E·L + M·log E)` instead of `O(M·E·L)`.
class FileMutationIndex {
  final LineIndex lineIndex;
  final List<_Intervals> _whitelist;
  final List<_Intervals> _exclusions;

  factory FileMutationIndex(
    String text,
    List<Range> whitelist,
    List<Range> exclusions,
  ) {
    final lineIndex = LineIndex(text);
    return FileMutationIndex._(
      lineIndex,
      [for (final r in whitelist) _buildIntervals(r, text, lineIndex)],
      [for (final r in exclusions) _buildIntervals(r, text, lineIndex)],
    );
  }

  FileMutationIndex._(this.lineIndex, this._whitelist, this._exclusions);

  /// True when the span [start, end) is inside the whitelist (or the
  /// whitelist is empty) and overlaps no exclusion range - identical
  /// semantics to `_isPositionOk` in the naive path, queried for a span.
  bool positionOk(int start, int end) {
    return (_whitelist.isEmpty || _anyCovered(_whitelist, start)) &&
        (_whitelist.isEmpty || _anyCovered(_whitelist, end)) &&
        !_anyOverlaps(_exclusions, start, end);
  }

  static bool _anyCovered(List<_Intervals> ranges, int position) {
    for (final r in ranges) {
      if (r.contains(position)) {
        return true;
      }
    }
    return false;
  }

  static bool _anyOverlaps(List<_Intervals> ranges, int start, int end) {
    for (final r in ranges) {
      if (r.overlaps(start, end)) {
        return true;
      }
    }
    return false;
  }

  /// Whether any exclusion range overlaps [start, end) in [text].
  ///
  /// Shares the exact per-range interval building ([_buildIntervals]) and the
  /// same [_Intervals.overlaps] test with the indexed [positionOk] path, so the
  /// non-indexed `_isPositionOk` fallback stays 100% semantically identical.
  static bool exclusionsOverlap(
    List<Range> exclusions,
    String text,
    int start,
    int end,
  ) {
    if (exclusions.isEmpty) return false;
    final lineIndex = LineIndex(text);
    final intervals = <_Intervals>[
      for (final r in exclusions) _buildIntervals(r, text, lineIndex),
    ];
    return _anyOverlaps(intervals, start, end);
  }

  static _Intervals _buildIntervals(
    Range range,
    String text,
    LineIndex lineIndex,
  ) => switch (range) {
    RegexRange() => _fromMatches(range.pattern.allMatches(text)),
    LineRange() => _fromLineRange(range, lineIndex),
    TokenRange() => _fromTokenRange(range, text),
    CharRange() => _Intervals._(<int>[range.start], <int>[range.end]),
  };

  static _Intervals _fromMatches(Iterable<Match> matches) {
    final starts = <int>[];
    final ends = <int>[];
    for (final m in matches) {
      if (starts.isNotEmpty && m.start <= ends[ends.length - 1]) {
        if (m.end > ends[ends.length - 1]) {
          ends[ends.length - 1] = m.end;
        }
      } else {
        starts.add(m.start);
        ends.add(m.end);
      }
    }
    return _Intervals._(starts, ends);
  }

  /// Inclusive line ranges become `[start-of-first-line, after-end-of-last-line)`.
  ///
  /// The offsets come straight from the line-start table, so this is O(1) per
  /// range. When the range reaches the last line the end is EOF-inclusive:
  /// [LineRange.isInRange] treats `position == text.length` as inside a range
  /// covering the last line, so the half-open interval must extend past it.
  static _Intervals _fromLineRange(LineRange range, LineIndex lineIndex) {
    final empty = _Intervals._(<int>[], <int>[]);
    if (range.end < range.start || range.end < 1) {
      return empty;
    }
    final lineStarts = lineIndex._lineStarts;
    final firstIndex = range.start - 1;
    if (firstIndex >= lineStarts.length) {
      return empty;
    }
    final begin = firstIndex <= 0 ? 0 : lineStarts[firstIndex];
    final end = range.end < lineStarts.length
        ? lineStarts[range.end]
        : lineIndex._textLength + 1;
    if (end <= begin) {
      return empty;
    }
    return _Intervals._(<int>[begin], <int>[end]);
  }

  /// Token ranges: repeat the naive scan, but only once, producing the same
  /// intervals the per-position implementation derives on demand.
  static _Intervals _fromTokenRange(TokenRange range, String text) {
    final starts = <int>[];
    final ends = <int>[];
    var searchFrom = 0;
    while (searchFrom < text.length) {
      final start = text.indexOf(range.startToken, searchFrom);
      if (start < 0) {
        break;
      }
      final endTokenPos = text.indexOf(range.endToken, start + 1);
      if (endTokenPos < 0) {
        break;
      }
      final end = endTokenPos + range.endToken.length;
      if (end > start) {
        starts.add(start);
        ends.add(end);
      }
      searchFrom = start + 1;
    }
    return _Intervals._(_mergeStarts(starts, ends), ends);
  }

  static List<int> _mergeStarts(List<int> starts, List<int> ends) {
    final mergedStarts = <int>[];
    final mergedEnds = <int>[];
    for (var i = 0; i < starts.length; i++) {
      if (mergedEnds.isNotEmpty && starts[i] <= mergedEnds.last) {
        if (ends[i] > mergedEnds.last) {
          mergedEnds[mergedEnds.length - 1] = ends[i];
        }
      } else {
        mergedStarts.add(starts[i]);
        mergedEnds.add(ends[i]);
      }
    }
    ends.clear();
    ends.addAll(mergedEnds);
    return mergedStarts;
  }
}
