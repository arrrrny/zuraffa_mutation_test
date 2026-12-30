// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

part of '../schema.dart';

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
  /// The helper goes directly after the semicolon of the last leading
  /// directive (or before the first line of code when there is no directive)
  /// so that the line numbers of the original source are preserved exactly.
  /// Leading comments, shebangs, and annotations before a directive are
  /// skipped, so the insertion point is never before a `library`/`import`
  /// keyword. Returns -1 for a part file, which cannot carry an import.
  static int directiveInsertOffset(String source) {
    final n = source.length;
    var i = _skipShebang(source, 0);
    var lastDirectiveEnd = -1;
    var sawDirective = false;
    var sawPartOf = false;
    while (true) {
      i = _skipTriviaAndAnnotations(source, i);
      if (i >= n) break;
      final keyword = _directiveKeywordAt(source, i);
      if (keyword == null) {
        // First non-directive content: after the last directive if there
        // was one, otherwise before any leading annotation (the start of
        // the first content line).
        return sawPartOf
            ? -1
            : (sawDirective
                  ? lastDirectiveEnd
                  : _leadingContentLineStart(source));
      }
      final semicolon = _findDirectiveSemicolon(source, i);
      if (semicolon < 0) break;
      lastDirectiveEnd = semicolon + 1;
      sawDirective = true;
      if (keyword == 'part of') sawPartOf = true;
      i = semicolon + 1;
    }
    if (sawPartOf) return -1;
    if (sawDirective) return lastDirectiveEnd;
    return _leadingContentLineStart(source);
  }

  /// Offset after a leading `#!` shebang line, or [start] when there is none.
  static int _skipShebang(String source, int start) {
    if (!source.startsWith('#!', start)) return start;
    final nl = source.indexOf('\n', start);
    return nl < 0 ? source.length : nl + 1;
  }

  /// Skips whitespace, line/block comments, and annotations, returning the
  /// offset of the next significant token.
  static int _skipTriviaAndAnnotations(String source, int i) {
    final n = source.length;
    while (i < n) {
      final c = source[i];
      if (c == ' ' || c == '\t' || c == '\r' || c == '\n') {
        i++;
        continue;
      }
      if (c == '/' && i + 1 < n && source[i + 1] == '/') {
        final nl = source.indexOf('\n', i);
        i = nl < 0 ? n : nl + 1;
        continue;
      }
      if (c == '/' && i + 1 < n && source[i + 1] == '*') {
        final end = source.indexOf('*/', i + 2);
        i = end < 0 ? n : end + 2;
        continue;
      }
      if (c == '@') {
        i = _skipAnnotation(source, i);
        continue;
      }
      break;
    }
    return i;
  }

  /// Skips one annotation (`@name`, `@name.args`, `@name(args)`) starting at
  /// the `@`, returning the offset just past it.
  static int _skipAnnotation(String source, int i) {
    final n = source.length;
    i++; // the '@'
    while (i < n) {
      final c = source[i];
      if (_isIdentifierChar(c) || c == '.') {
        i++;
      } else {
        break;
      }
    }
    if (i < n && source[i] == '(') {
      i = _skipBalancedParens(source, i);
    }
    return i;
  }

  /// Skips a balanced `(...)` group starting at the `(`, handling nested
  /// parens, strings, and comments; returns the offset just past the `)`.
  static int _skipBalancedParens(String source, int i) {
    final n = source.length;
    var depth = 0;
    while (i < n) {
      final c = source[i];
      if (c == '\'' || c == '"') {
        i = _skipString(source, i);
        continue;
      }
      if (c == '/' && i + 1 < n && source[i + 1] == '/') {
        final nl = source.indexOf('\n', i);
        i = nl < 0 ? n : nl + 1;
        continue;
      }
      if (c == '/' && i + 1 < n && source[i + 1] == '*') {
        final end = source.indexOf('*/', i + 2);
        i = end < 0 ? n : end + 2;
        continue;
      }
      if (c == '(') {
        depth++;
      } else if (c == ')') {
        depth--;
        if (depth == 0) return i + 1;
      }
      i++;
    }
    return n;
  }

  /// Skips a string literal starting at the opening quote, handling escapes
  /// and triple quotes; returns the offset just past the closing delimiter.
  static int _skipString(String source, int i) {
    final n = source.length;
    final quote = source[i];
    final triple =
        i + 2 < n && source[i + 1] == quote && source[i + 2] == quote;
    final quoteLength = triple ? 3 : 1;
    i += quoteLength;
    while (i < n) {
      final c = source[i];
      if (c == '\\') {
        i += 2;
        continue;
      }
      if (c == quote) {
        if (triple) {
          if (i + 2 < n && source[i + 1] == quote && source[i + 2] == quote) {
            return i + 3;
          }
          i++;
          continue;
        }
        return i + 1;
      }
      if (!triple && c == '\n') return i; // unterminated single-line string
      i++;
    }
    return n;
  }

  /// If a directive keyword starts at [i], returns it (`library`, `import`,
  /// `export`, `part`, or `part of`); otherwise null.
  static String? _directiveKeywordAt(String source, int i) {
    final n = source.length;
    if (_startsKeyword(source, i, 'library')) return 'library';
    if (_startsKeyword(source, i, 'import')) return 'import';
    if (_startsKeyword(source, i, 'export')) return 'export';
    if (_startsKeyword(source, i, 'part')) {
      var j = i + 4;
      while (j < n &&
          (source[j] == ' ' ||
              source[j] == '\t' ||
              source[j] == '\r' ||
              source[j] == '\n')) {
        j++;
      }
      return _startsKeyword(source, j, 'of') ? 'part of' : 'part';
    }
    return null;
  }

  static bool _startsKeyword(String source, int i, String keyword) {
    if (!source.startsWith(keyword, i)) return false;
    final after = i + keyword.length;
    return after >= source.length || !_isIdentifierChar(source[after]);
  }

  static bool _isIdentifierChar(String c) {
    final code = c.codeUnitAt(0);
    return (code >= 0x61 && code <= 0x7A) || // a-z
        (code >= 0x41 && code <= 0x5A) || // A-Z
        (code >= 0x30 && code <= 0x39) || // 0-9
        c == '_' ||
        code == 0x24; // '$'
  }

  /// Finds the `;` terminating the directive starting at [i], tracking
  /// bracket nesting and skipping strings/comments; returns its index or -1.
  static int _findDirectiveSemicolon(String source, int i) {
    final n = source.length;
    var paren = 0;
    var bracket = 0;
    var brace = 0;
    while (i < n) {
      final c = source[i];
      if (c == '\'' || c == '"') {
        i = _skipString(source, i);
        continue;
      }
      if (c == '/' && i + 1 < n && source[i + 1] == '/') {
        final nl = source.indexOf('\n', i);
        i = nl < 0 ? n : nl + 1;
        continue;
      }
      if (c == '/' && i + 1 < n && source[i + 1] == '*') {
        final end = source.indexOf('*/', i + 2);
        i = end < 0 ? n : end + 2;
        continue;
      }
      switch (c) {
        case '(':
          paren++;
        case ')':
          paren--;
        case '[':
          bracket++;
        case ']':
          bracket--;
        case '{':
          brace++;
        case '}':
          brace--;
        case ';':
          if (paren == 0 && bracket == 0 && brace == 0) return i;
      }
      i++;
    }
    return -1;
  }

  /// Start of the first line that is not blank, a line comment, or
  /// block-comment content — the fallback insertion point when a file has no
  /// directives. Annotation lines count as content, so the offset lands
  /// before them, matching the previous behavior.
  static int _leadingContentLineStart(String source) {
    final n = source.length;
    var i = _skipShebang(source, 0);
    var inBlockComment = false;
    while (i < n) {
      final lineStart = i;
      final nl = source.indexOf('\n', i);
      final lineEnd = nl < 0 ? n : nl;
      final code = _lineCode(source.substring(i, lineEnd), inBlockComment);
      inBlockComment = code.$2;
      final trimmed = code.$1.trim();
      if (trimmed.isEmpty || trimmed.startsWith('//')) {
        i = nl < 0 ? n : nl + 1;
        continue;
      }
      return lineStart;
    }
    return n;
  }
}

class _Operation {
  final int start;
  final int end;
  final String text;

  _Operation(this.start, this.end, this.text);
}
