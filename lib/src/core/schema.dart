// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

/// The environment variable that selects the active mutant at runtime.
const String activeMutantEnvironmentVariable = 'MUTATION_TEST_ACTIVE_ID';

/// A mutant expressed as an exact span replacement in the original source.
///
/// The classic mutation engine applies a mutation by writing a whole mutated
/// file to disk. A schema mutant keeps the span that changed, so that the
/// schema engine can wrap it into a runtime switch instead.
class SchemaMutant {
  /// Deterministic identifier of this mutant, used as the runtime selector.
  final String id;

  /// Start offset of the mutated span in the original source.
  final int start;

  /// End offset of the mutated span in the original source.
  final int end;

  /// The text of the original source that is replaced.
  final String original;

  /// The text that replaces [original] when this mutant is active.
  final String replacement;

  SchemaMutant(this.id, this.start, this.end, this.original, this.replacement);

  /// Creates a mutant from the mutated text of a whole file.
  ///
  /// [mutatedText] is the full file content with this mutant applied and
  /// [source] is the unmodified file content.
  factory SchemaMutant.fromMutatedCode(
    String id,
    int start,
    int end,
    String mutatedText,
    String source,
  ) {
    final original = source.substring(start, end);
    final length = (end - start) + (mutatedText.length - source.length);
    final replacement = mutatedText.substring(start, start + length);
    if (source.substring(0, start) + replacement + source.substring(end) !=
        mutatedText) {
      throw StateError('Mutated span does not describe the mutated text!');
    }
    return SchemaMutant(id, start, end, original, replacement);
  }
}

/// Names of the runtime helper injected into a schema-instrumented source.
class SchemaHelpers {
  /// Prefix of the injected `dart:io` import.
  final String ioPrefix;

  /// Name of the top level variable holding the active mutant id.
  final String activeId;

  /// Name of the function checking if a given mutant id is active.
  final String guardFunction;

  SchemaHelpers(this.ioPrefix, this.activeId, this.guardFunction);

  /// The declarations injected into the source file.
  ///
  /// Everything is kept on a single line and inserted after the last
  /// directive so that no line number of the original source moves.
  String get declarations =>
      "import 'dart:io' as $ioPrefix; "
      'final String $activeId = $ioPrefix'
      ".Platform.environment['$activeMutantEnvironmentVariable'] ?? ''; "
      'bool $guardFunction(String id) => $activeId == id;';
}

/// One mutant guarded by a runtime switch.
///
/// The source in [[start], [end]) is replaced by [guard] in the instrumented
/// file. [original] is the replaced source segment and [replacement] is the
/// same segment with the mutant applied.
class SchemaGuard {
  final SchemaMutant mutant;
  final int start;
  final int end;
  final String original;
  final String replacement;
  final String guard;

  /// Whether the guard is an expression or a statement.
  final bool expression;

  SchemaGuard(
    this.mutant,
    this.start,
    this.end,
    this.original,
    this.replacement,
    this.guard, {
    required this.expression,
  });
}

/// A mutant that could not be expressed as a guard.
class SchemaFallback {
  final SchemaMutant mutant;
  final String reason;

  SchemaFallback(this.mutant, this.reason);
}

/// The result of planning the schema instrumentation of one source file.
class SchemaPlan {
  /// Batches of guards with non overlapping spans. One batch is compiled at a
  /// time so that every mutant of the batch can be switched at runtime.
  final List<List<SchemaGuard>> batches;

  /// Mutants that must run through the classic per mutant path.
  final List<SchemaFallback> fallbacks;

  SchemaPlan(this.batches, this.fallbacks);

  /// Number of mutants that are part of a schema batch.
  int get guardedCount => batches.fold(0, (sum, batch) => sum + batch.length);
}

/// A pair of matching brackets in the source.
class _Pair {
  final int open;
  final int close;

  _Pair(this.open, this.close);
}

/// Builds and renders the schema instrumentation of a source file.
///
/// A schema turns every eligible mutation into a runtime switch:
///
/// ```dart
/// // classic: the file is rewritten for every mutant
/// if (a == b) { ... }
/// // schema: one instrumented file, the active id selects the mutant
/// if ((_mtOn('m0') ? (a != b) : (a == b))) { ... }
/// ```
///
/// The instrumented file is written once per batch, then every mutant of the
/// batch is evaluated by setting [activeMutantEnvironmentVariable].
class SchemaEngine {
  /// Names of the runtime helper for [source], unique in the source.
  static SchemaHelpers helpers(String source) {
    final used = <String>{};
    String unique(String base) {
      var name = base;
      while (source.contains(name) || used.contains(name)) {
        name = '${name}_';
      }
      used.add(name);
      return name;
    }

    return SchemaHelpers(unique('_mtIo'), unique('_mtId'), unique('_mtOn'));
  }

  /// Plans the schema batches for [mutants].
  static SchemaPlan plan(String source, List<SchemaMutant> mutants) {
    if (directiveInsertOffset(source) < 0) {
      return SchemaPlan([], [
        for (final mutant in mutants)
          SchemaFallback(
            mutant,
            'part files cannot import the runtime helper - '
            'the mutation needs the classic path',
          ),
      ]);
    }
    final helpers = SchemaEngine.helpers(source);
    // The mask and the bracket pairs are pure functions of the source; build
    // them once instead of once per mutant.
    final mask = codeMask(source);
    final pairs = _bracketPairs(source, mask);
    final guards = <SchemaGuard>[];
    final fallbacks = <SchemaFallback>[];
    for (final mutant in mutants) {
      final guard = _guardFor(source, mutant, helpers, mask, pairs);
      if (guard == null) {
        fallbacks.add(
          SchemaFallback(mutant, _fallbackReason(source, mutant, mask)),
        );
      } else {
        guards.add(guard);
      }
    }
    return SchemaPlan(partition(guards), fallbacks);
  }

  /// Splits [guards] into batches whose spans do not overlap.
  ///
  /// A mutation nested in the guard of another one lands in a later batch.
  /// The result is deterministic for a given input order.
  static List<List<SchemaGuard>> partition(List<SchemaGuard> guards) {
    final remaining = [...guards]
      ..sort((lhs, rhs) {
        final byStart = lhs.start.compareTo(rhs.start);
        return byStart != 0 ? byStart : lhs.end.compareTo(rhs.end);
      });
    final batches = <List<SchemaGuard>>[];
    while (remaining.isNotEmpty) {
      final batch = <SchemaGuard>[];
      final rest = <SchemaGuard>[];
      for (final guard in remaining) {
        if (batch.isEmpty || batch.last.end <= guard.start) {
          batch.add(guard);
        } else {
          rest.add(guard);
        }
      }
      batches.add(batch);
      remaining
        ..clear()
        ..addAll(rest);
    }
    return batches;
  }

  /// Builds the guard of [mutant] or returns null when it is not expressible
  /// as a type safe switch.
  ///
  /// [mask] and [pairs] are [codeMask] and the bracket pairs of [source];
  /// [plan] builds them once and passes them to every mutant.
  static SchemaGuard? _guardFor(
    String source,
    SchemaMutant mutant,
    SchemaHelpers helpers,
    List<bool> mask,
    List<_Pair> pairs,
  ) {
    if (mutant.start < 0 ||
        mutant.end > source.length ||
        mutant.start >= mutant.end) {
      return null;
    }
    if (mutant.original.contains('\n') || mutant.replacement.contains('\n')) {
      return null;
    }
    if (!_isCode(mask, mutant.start, mutant.end)) {
      return null;
    }
    final pair = _enclosingPair(pairs, mutant.start, mutant.end);
    if (pair != null) {
      final opener = source[pair.open];
      if (opener == '(' || opener == '[') {
        final chunk = _chunkContaining(
          source,
          mask,
          pair.open + 1,
          pair.close,
          mutant.start,
          mutant.end,
        );
        if (chunk != null &&
            _isExpressionChunk(source.substring(chunk[0], chunk[1]))) {
          return _expressionGuard(source, mutant, chunk[0], chunk[1], helpers);
        }
      }
    }
    return _statementGuard(source, mask, mutant, helpers);
  }

  /// Explains why [mutant] could not be planned as a guard.
  static String _fallbackReason(
    String source,
    SchemaMutant mutant,
    List<bool> mask,
  ) {
    if (mutant.original.contains('\n') || mutant.replacement.contains('\n')) {
      return 'the mutation spans multiple lines';
    }
    if (!_isCode(mask, mutant.start, mutant.end)) {
      return 'the mutation is inside a string or a comment';
    }
    return 'no type safe expression or statement switch found';
  }

  /// Renders [source] with [guards] applied and the runtime helper injected.
  static String render(String source, List<SchemaGuard> guards) {
    final helpers = SchemaEngine.helpers(source);
    final insert = directiveInsertOffset(source);
    final operations =
        <_Operation>[
          _Operation(
            insert < 0 ? 0 : insert,
            insert < 0 ? 0 : insert,
            ' ${helpers.declarations} ',
          ),
          for (final guard in guards)
            _Operation(guard.start, guard.end, guard.guard),
        ]..sort((lhs, rhs) {
          final byStart = lhs.start.compareTo(rhs.start);
          return byStart != 0 ? byStart : lhs.end.compareTo(rhs.end);
        });
    final buffer = StringBuffer();
    var cursor = 0;
    for (final operation in operations) {
      if (operation.start < cursor) {
        continue;
      }
      buffer.write(source.substring(cursor, operation.start));
      buffer.write(operation.text);
      cursor = operation.end;
    }
    buffer.write(source.substring(cursor));
    return buffer.toString();
  }

  /// Offset at which the runtime helper is inserted into [source].
  ///
  /// The helper goes directly after the semicolon of the last directive (or
  /// before the first line of code when there is no directive) so that the
  /// line numbers of the original source are preserved exactly.
  /// Returns -1 for a part file, which cannot carry an import.
  static int directiveInsertOffset(String source) {
    var offset = 0;
    var insert = -1;
    var inBlockComment = false;
    var inDirective = false;
    for (final line in source.split('\n')) {
      final lineStart = offset;
      offset = lineStart + line.length + 1;
      final code = _lineCode(line, inBlockComment);
      inBlockComment = code.$2;
      final text = code.$1;
      final trimmed = text.trim();
      if (inDirective) {
        final semicolon = text.indexOf(';');
        if (semicolon >= 0) {
          insert = lineStart + semicolon + 1;
          inDirective = false;
        }
        continue;
      }
      if (trimmed.isEmpty || trimmed.startsWith('//')) {
        continue;
      }
      if (lineStart == 0 && trimmed.startsWith('#!')) {
        continue;
      }
      final directive =
          trimmed.startsWith('import ') ||
          trimmed.startsWith('export ') ||
          trimmed.startsWith('library ') ||
          trimmed.startsWith('part ');
      if (!directive) {
        return insert >= 0 ? insert : lineStart;
      }
      if (trimmed.startsWith('part of')) {
        return -1;
      }
      final semicolon = text.indexOf(';');
      if (semicolon >= 0) {
        insert = lineStart + semicolon + 1;
      } else {
        inDirective = true;
      }
    }
    return insert >= 0 ? insert : source.length;
  }
}

class _Operation {
  final int start;
  final int end;
  final String text;

  _Operation(this.start, this.end, this.text);
}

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
