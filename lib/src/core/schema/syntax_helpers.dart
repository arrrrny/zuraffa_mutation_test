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

/// Whether [chunk] can be wrapped into a ternary guard as an expression.
///
/// A multi line chunk cannot: the guard repeats the chunk in both branches, so
/// every newline would be emitted twice and every later line number would
/// move. A declaration such as the `var i = 0` of a `for` initializer cannot
/// either: it is not an expression, so the instrumented file would not
/// compile. Both cases fall through to the statement guard instead.
bool _isExpressionChunk(String chunk) {
  if (chunk.contains('\n')) {
    return false;
  }
  return !_rejectedStatement(chunk);
}

SchemaGuard _expressionGuard(
  String source,
  SchemaMutant mutant,
  int start,
  int end,
  SchemaHelpers helpers,
) {
  final original = source.substring(start, end);
  final replacement = _apply(original, mutant, start);
  final guard =
      "(${helpers.guardFunction}('${mutant.id}') ? ($replacement) : ($original))";
  return SchemaGuard(
    mutant,
    start,
    end,
    original,
    replacement,
    guard,
    expression: true,
  );
}

String _apply(String segment, SchemaMutant mutant, int segmentStart) {
  final relStart = mutant.start - segmentStart;
  final relEnd = mutant.end - segmentStart;
  return segment.substring(0, relStart) +
      mutant.replacement +
      segment.substring(relEnd);
}

SchemaGuard? _statementGuard(
  String source,
  List<bool> mask,
  SchemaMutant mutant,
  SchemaHelpers helpers,
) {
  final lineStart = source.lastIndexOf('\n', mutant.start - 1) + 1;
  var lineEnd = source.indexOf('\n', mutant.end);
  if (lineEnd < 0) {
    lineEnd = source.length;
  }
  if (mutant.end > lineEnd) {
    return null;
  }
  var codeEnd = lineEnd;
  for (var i = lineStart; i + 1 < lineEnd; i++) {
    if (!mask[i] &&
        source[i] == '/' &&
        (source[i + 1] == '/' || source[i + 1] == '*')) {
      codeEnd = i;
      break;
    }
  }
  var start = lineStart;
  while (start < codeEnd && _isSpace(source[start])) {
    start++;
  }
  var end = codeEnd;
  while (end > start && _isSpace(source[end - 1])) {
    end--;
  }
  if (start >= end || mutant.start < start || mutant.end > end) {
    return null;
  }
  final original = source.substring(start, end);
  final expression = _expressionRegion(source, mask, start, end, mutant);
  if (expression != null) {
    return _expressionGuard(
      source,
      mutant,
      expression[0],
      expression[1],
      helpers,
    );
  }
  if (!_isBalanced(source, mask, start, end)) {
    return null;
  }
  if (_rejectedStatement(original)) {
    return null;
  }
  final replacement = _apply(original, mutant, start);
  final guard =
      "if (${helpers.guardFunction}('${mutant.id}')) { $replacement } else { $original }";
  return SchemaGuard(
    mutant,
    start,
    end,
    original,
    replacement,
    guard,
    expression: false,
  );
}

bool _isBalanced(String source, List<bool> mask, int start, int end) {
  var depth = 0;
  for (var i = start; i < end; i++) {
    if (!mask[i]) {
      continue;
    }
    final c = source[i];
    if (c == '(' || c == '[' || c == '{') {
      depth++;
    } else if (c == ')' || c == ']' || c == '}') {
      depth--;
      if (depth < 0) {
        return false;
      }
    }
  }
  return depth == 0;
}

/// Finds the expression on a line that contains [mutant].
///
/// The region starts after the last `=>`, `=` or `return`/`throw`/`yield`
/// before the mutant and ends at the next top level `;`. Returns null if the
/// line has no such boundary.
List<int>? _expressionRegion(
  String source,
  List<bool> mask,
  int start,
  int end,
  SchemaMutant mutant,
) {
  var boundary = -1;
  var depth = 0;
  for (var i = start; i < end; i++) {
    if (!mask[i]) {
      continue;
    }
    final c = source[i];
    if (c == '(' || c == '[' || c == '{') {
      depth++;
      continue;
    }
    if (c == ')' || c == ']' || c == '}') {
      depth--;
      continue;
    }
    if (depth != 0) {
      continue;
    }
    final length = _boundaryLength(source, i);
    if (length > 0) {
      final after = i + length;
      if (after <= mutant.start) {
        boundary = after;
      }
      i += length - 1;
    }
  }
  if (boundary < 0) {
    return null;
  }
  var regionStart = boundary;
  while (regionStart < end && _isSpace(source[regionStart])) {
    regionStart++;
  }
  var regionEnd = end;
  var regionDepth = 0;
  for (var i = regionStart; i < end; i++) {
    if (!mask[i]) {
      continue;
    }
    final c = source[i];
    if (c == '(' || c == '[' || c == '{') {
      regionDepth++;
    } else if (c == ')' || c == ']' || c == '}') {
      regionDepth--;
    } else if (c == ';' && regionDepth == 0 && i >= mutant.end) {
      regionEnd = i;
      break;
    }
  }
  while (regionEnd > regionStart && _isSpace(source[regionEnd - 1])) {
    regionEnd--;
  }
  if (regionStart >= regionEnd ||
      mutant.start < regionStart ||
      mutant.end > regionEnd) {
    return null;
  }
  if (!_isBalanced(source, mask, regionStart, regionEnd)) {
    return null;
  }
  return [regionStart, regionEnd];
}

/// Length of the expression boundary token at [position], 0 if there is none.
int _boundaryLength(String source, int position) {
  final c = source[position];
  if (c == '=') {
    if (position + 1 < source.length && source[position + 1] == '>') {
      return 2;
    }
    final previous = position > 0 ? source[position - 1] : '';
    final next = position + 1 < source.length ? source[position + 1] : '';
    if (previous != '=' &&
        next != '=' &&
        next != '>' &&
        !'!<>+-*/%&|^'.contains(previous)) {
      return 1;
    }
    return 0;
  }
  for (final keyword in ['return', 'throw', 'yield']) {
    if (source.startsWith(keyword, position) &&
        (position == 0 || !_isIdentifier(source[position - 1])) &&
        position + keyword.length < source.length &&
        _isSpace(source[position + keyword.length])) {
      return keyword.length;
    }
  }
  return 0;
}

const List<String> _rejectedPrefixes = [
  'case ',
  'default:',
  'else',
  'final ',
  'var ',
  'const ',
  'late ',
  'static ',
  'class ',
  'enum ',
  'mixin ',
  'extension ',
  'typedef ',
  'abstract ',
  'import ',
  'export ',
  'part ',
  'library ',
];

const List<String> _statementPrefixes = [
  'return',
  'throw',
  'rethrow',
  'assert',
  'await',
  'yield',
  'if',
  'for',
  'while',
  'switch',
  'try',
  'do',
  'break',
  'continue',
];

bool _rejectedStatement(String body) {
  if (body.isEmpty || '})]@'.contains(body[0])) {
    return true;
  }
  for (final prefix in _rejectedPrefixes) {
    if (body.startsWith(prefix)) {
      return true;
    }
  }
  if (body.endsWith(':')) {
    return true;
  }
  for (final prefix in _statementPrefixes) {
    if (body.startsWith(prefix)) {
      return false;
    }
  }
  // Reject method/function declarations like `bool f(int a) => a;`.
  if (RegExp(r'^[A-Za-z_$][\w$<>?,\.\[\]\s]*\s+[A-Za-z_$][\w$]*\s*\(')
      .hasMatch(body)) {
    return true;
  }
  // Reject declarations with an initializer like `int x = 1;`.
  if (RegExp(r'^[A-Za-z_$][\w$<>?,\.\[\]]*\s+[A-Za-z_$][\w$]*\s*=')
      .hasMatch(body)) {
    return true;
  }
  return false;
}
