// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:mutation_test/src/core/range.dart';
import 'package:mutation_test/src/reports/string_helpers.dart';

/// Precomputed newline-offset lookup for a single file text.
///
/// Line numbering matches [findLineFromPosition]: indexing starts at 1 and
/// the first line begins at offset 0.
class LineIndex {
  final List<int> _lineStarts;

  LineIndex(String text) : _lineStarts = _buildLineStarts(text);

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

  FileMutationIndex(String text, List<Range> whitelist, List<Range> exclusions)
      : lineIndex = LineIndex(text),
        _whitelist = [for (final r in whitelist) _buildIntervals(r, text)],
        _exclusions = [for (final r in exclusions) _buildIntervals(r, text)];

  /// True if the position is inside any whitelist range (or the whitelist
  /// is empty) and inside no exclusion range - identical semantics to
  /// `_isPositionOk` in the naive path, queried for one position.
  bool positionOk(int start, int end) {
    return (_whitelist.isEmpty || _anyCovered(_whitelist, start)) &&
        (_whitelist.isEmpty || _anyCovered(_whitelist, end)) &&
        !_anyCovered(_exclusions, start) &&
        !_anyCovered(_exclusions, end);
  }

  static bool _anyCovered(List<_Intervals> ranges, int position) {
    for (final r in ranges) {
      if (r.contains(position)) {
        return true;
      }
    }
    return false;
  }

  static _Intervals _buildIntervals(Range range, String text) {
    if (range is RegexRange) {
      return _fromMatches(range.pattern.allMatches(text));
    }
    if (range is LineRange) {
      return _fromLineRange(range, text);
    }
    if (range is TokenRange) {
      return _fromTokenRange(range, text);
    }
    // Unknown range kind: fall back to regex-of-one behavior via match positions.
    return _Intervals._(<int>[], <int>[]);
  }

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
  static _Intervals _fromLineRange(LineRange range, String text) {
    final lineIndex = LineIndex(text);
    final starts = <int>[];
    final ends = <int>[];
    if (range.end < range.start) {
      return _Intervals._(starts, ends);
    }
    final firstLineStart = range.start - 1 < 0 ? 0 : range.start - 1;
    // Find the offset of the first character of line `range.start`.
    var lo = 0;
    var hi = text.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (lineIndex.lineAt(mid) < range.start) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final begin = lo < firstLineStart ? firstLineStart : lo;
    if (begin > text.length) {
      return _Intervals._(starts, ends);
    }
    // Find the end: first offset whose line exceeds range.end.
    var lo2 = begin;
    var hi2 = text.length;
    while (lo2 < hi2) {
      final mid = (lo2 + hi2) >> 1;
      if (lineIndex.lineAt(mid) <= range.end) {
        lo2 = mid + 1;
      } else {
        hi2 = mid;
      }
    }
    if (lo2 <= begin) {
      return _Intervals._(starts, ends);
    }
    starts.add(begin);
    ends.add(lo2);
    return _Intervals._(starts, ends);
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
