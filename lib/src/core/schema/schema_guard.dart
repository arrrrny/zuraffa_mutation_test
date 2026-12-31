// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

part of '../schema.dart';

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
    // Keyword boundary: `double x = ...` starts with the `do` prefix but is a
    // declaration, not a do-statement — the word-boundary check keeps the
    // declaration regexes below in charge (MT-09; the syntactic engine's
    // swapArguments rule carries the same guard).
    if (_startsWithKeyword(body, prefix)) {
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

/// Whether [body] starts with the exact [keyword]: the next code unit after
/// the keyword must not be an identifier character (`do` must not match
/// `double`, `for` must not match `forEach`).
bool _startsWithKeyword(String body, String keyword) {
  if (!body.startsWith(keyword)) return false;
  if (body.length == keyword.length) return true;
  final next = body.codeUnitAt(keyword.length);
  final isIdent =
      (next >= 0x30 && next <= 0x39) ||
      (next >= 0x41 && next <= 0x5A) ||
      (next >= 0x61 && next <= 0x7A) ||
      next == 0x5F ||
      next == 0x24;
  return !isIdent;
}
