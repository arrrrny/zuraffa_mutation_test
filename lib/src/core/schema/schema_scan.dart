// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

part of '../schema.dart';

/// The code part of [line] and the block comment state after it.
(String, bool) _lineCode(String line, bool inBlockComment) {
  final code = StringBuffer();
  var i = 0;
  var block = inBlockComment;
  while (i < line.length) {
    if (block) {
      final end = line.indexOf('*/', i);
      if (end < 0) {
        return (code.toString(), true);
      }
      i = end + 2;
      block = false;
      continue;
    }
    if (line.startsWith('//', i)) {
      break;
    }
    if (line.startsWith('/*', i)) {
      block = true;
      i += 2;
      continue;
    }
    code.write(line[i]);
    i++;
  }
  return (code.toString(), block);
}

/// Marks every character of [source] that belongs to code.
///
/// Characters inside strings and comments are marked false. This keeps the
/// bracket matching and chunk splitting away from text that only looks like
/// code.
List<bool> codeMask(String source) {
  final mask = List<bool>.filled(source.length, true);
  var i = 0;
  while (i < source.length) {
    final c = source[i];
    if (c == '/' && i + 1 < source.length && source[i + 1] == '/') {
      while (i < source.length && source[i] != '\n') {
        mask[i] = false;
        i++;
      }
      continue;
    }
    if (c == '/' && i + 1 < source.length && source[i + 1] == '*') {
      var depth = 1;
      mask[i] = false;
      mask[i + 1] = false;
      i += 2;
      while (i < source.length && depth > 0) {
        if (source[i] == '/' && i + 1 < source.length && source[i + 1] == '*') {
          depth++;
          mask[i] = false;
          mask[i + 1] = false;
          i += 2;
        } else if (source[i] == '*' &&
            i + 1 < source.length &&
            source[i + 1] == '/') {
          depth--;
          mask[i] = false;
          mask[i + 1] = false;
          i += 2;
        } else {
          mask[i] = false;
          i++;
        }
      }
      continue;
    }
    if (c == "'" || c == '"') {
      final raw =
          i > 0 &&
          source[i - 1] == 'r' &&
          (i < 2 || !_isIdentifier(source[i - 2]));
      final triple =
          i + 2 < source.length && source[i + 1] == c && source[i + 2] == c;
      final quoteLength = triple ? 3 : 1;
      var j = i;
      for (var k = 0; k < quoteLength; k++) {
        mask[j] = false;
        j++;
      }
      while (j < source.length) {
        if (!raw && source[j] == '\\') {
          mask[j] = false;
          if (j + 1 < source.length) {
            mask[j + 1] = false;
          }
          j += 2;
          continue;
        }
        if (source[j] == c) {
          if (!triple) {
            mask[j] = false;
            j++;
            break;
          }
          if (j + 2 < source.length &&
              source[j + 1] == c &&
              source[j + 2] == c) {
            mask[j] = false;
            mask[j + 1] = false;
            mask[j + 2] = false;
            j += 3;
            break;
          }
        }
        if (!triple && source[j] == '\n') {
          break;
        }
        mask[j] = false;
        j++;
      }
      i = j;
      continue;
    }
    i++;
  }
  return mask;
}

bool _isIdentifier(String c) => RegExp(r'[\w$]').hasMatch(c);

bool _isCode(List<bool> mask, int start, int end) {
  for (var i = start; i < end; i++) {
    if (!mask[i]) {
      return false;
    }
  }
  return true;
}

String _closer(String opener) {
  if (opener == '(') {
    return ')';
  }
  if (opener == '[') {
    return ']';
  }
  return '}';
}

/// Finds the innermost bracket pair enclosing [[start], [end]).
_Pair? _enclosingPair(List<_Pair> pairs, int start, int end) {
  _Pair? best;
  for (final pair in pairs) {
    if (pair.open < start && end <= pair.close) {
      if (best == null || pair.close - pair.open < best.close - best.open) {
        best = pair;
      }
    }
  }
  return best;
}

/// All balanced bracket pairs of [source], using [mask] to skip strings and
/// comments.
List<_Pair> _bracketPairs(String source, List<bool> mask) {
  final stack = <int>[];
  final pairs = <_Pair>[];
  for (var i = 0; i < source.length; i++) {
    if (!mask[i]) {
      continue;
    }
    final c = source[i];
    if (c == '(' || c == '[' || c == '{') {
      stack.add(i);
    } else if (c == ')' || c == ']' || c == '}') {
      final index = stack.lastIndexWhere((open) => _closer(source[open]) == c);
      if (index >= 0) {
        final open = stack[index];
        stack.removeRange(index, stack.length);
        pairs.add(_Pair(open, i));
      }
    }
  }
  return pairs;
}

/// Returns the comma or semicolon separated chunk of [[from], [to]) that
/// contains [[start], [end]), trimmed. Returns null if the mutant crosses a
/// chunk boundary.
List<int>? _chunkContaining(
  String source,
  List<bool> mask,
  int from,
  int to,
  int start,
  int end,
) {
  var depth = 0;
  var chunkStart = from;
  for (var i = from; i <= to; i++) {
    final split =
        i == to ||
        (mask[i] && (source[i] == ',' || source[i] == ';') && depth == 0);
    if (!split) {
      if (mask[i]) {
        final c = source[i];
        if (c == '(' || c == '[' || c == '{') {
          depth++;
        } else if (c == ')' || c == ']' || c == '}') {
          depth--;
        }
      }
      continue;
    }
    if (chunkStart <= start && end <= i) {
      var first = chunkStart;
      var last = i;
      while (first < last && _isSpace(source[first])) {
        first++;
      }
      while (last > first && _isSpace(source[last - 1])) {
        last--;
      }
      if (first >= last) {
        return null;
      }
      return [first, last];
    }
    chunkStart = i + 1;
  }
  return null;
}

bool _isSpace(String c) => c == ' ' || c == '\t' || c == '\r';
