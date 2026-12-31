// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:zuraffa_mutation_test/src/core/errors.dart';
import 'package:zuraffa_mutation_test/src/core/mutation.dart';
import 'package:zuraffa_mutation_test/src/core/replacements.dart';
export 'package:zuraffa_mutation_test/src/core/mutation.dart';

/// The mutation engine used to produce mutants for a source file.
enum MutationEngine {
  /// Text based mutations driven by literal and regular expression rules.
  regex,

  /// Dart AST aware mutations driven by the rules in [astRuleDefinitions].
  ast,

  /// AST aware mutations resolved with static types via an
  /// [AnalysisContextCollection] (`package:analyzer`).
  ///
  /// Uncompilable mutants are filtered before they are produced: `String + String`,
  /// `List + List` and mismatched argument swaps are skipped, `*` only becomes
  /// `/` where the context accepts a `double`, and collection literals are
  /// cleared to an empty literal carrying the resolved element type.
  astResolved,
}

/// Stable identifiers of the AST mutation rules.
///
/// The identifiers follow the existing `builtin.*` conventions so a rule can
/// be enabled or disabled individually through `<engine mode="ast">` children.
abstract final class AstRuleIds {
  static const arithAdd = 'builtin.ast.arith.add';
  static const arithSub = 'builtin.ast.arith.sub';
  static const arithMul = 'builtin.ast.arith.mul';
  static const arithDiv = 'builtin.ast.arith.div';
  static const arithTruncDiv = 'builtin.ast.arith.trunc_div';
  static const arithMod = 'builtin.ast.arith.mod';
  static const opEq = 'builtin.ast.op.eq';
  static const opNeq = 'builtin.ast.op.neq';
  static const opLt = 'builtin.ast.op.lt';
  static const opLeq = 'builtin.ast.op.leq';
  static const opGt = 'builtin.ast.op.gt';
  static const opGeq = 'builtin.ast.op.geq';
  static const logicalAnd = 'builtin.ast.logical.and';
  static const logicalOr = 'builtin.ast.logical.or';
  static const addAssign = 'builtin.ast.op.add_assign';
  static const subAssign = 'builtin.ast.op.sub_assign';
  static const mulAssign = 'builtin.ast.op.mul_assign';
  static const divAssign = 'builtin.ast.op.div_assign';
  static const boolLiteral = 'builtin.ast.bool.literal';
  static const ifCondition = 'builtin.ast.if.condition';
  static const collectionClear = 'builtin.ast.list.clear';
  static const removeVoidCall = 'builtin.ast.function.removeVoidCall';
  static const swapArguments = 'builtin.ast.function.arg2';
}

/// A stable AST-aware mutation rule.
class AstRuleDefinition {
  const AstRuleDefinition(this.id);

  /// The stable rule identifier, following the `builtin.*` conventions.
  final String id;
}

/// All AST rules the engine knows, in a stable order.
const List<AstRuleDefinition> astRuleDefinitions = [
  AstRuleDefinition(AstRuleIds.arithAdd),
  AstRuleDefinition(AstRuleIds.arithSub),
  AstRuleDefinition(AstRuleIds.arithMul),
  AstRuleDefinition(AstRuleIds.arithDiv),
  AstRuleDefinition(AstRuleIds.arithTruncDiv),
  AstRuleDefinition(AstRuleIds.arithMod),
  AstRuleDefinition(AstRuleIds.opEq),
  AstRuleDefinition(AstRuleIds.opNeq),
  AstRuleDefinition(AstRuleIds.opLt),
  AstRuleDefinition(AstRuleIds.opLeq),
  AstRuleDefinition(AstRuleIds.opGt),
  AstRuleDefinition(AstRuleIds.opGeq),
  AstRuleDefinition(AstRuleIds.logicalAnd),
  AstRuleDefinition(AstRuleIds.logicalOr),
  AstRuleDefinition(AstRuleIds.addAssign),
  AstRuleDefinition(AstRuleIds.subAssign),
  AstRuleDefinition(AstRuleIds.mulAssign),
  AstRuleDefinition(AstRuleIds.divAssign),
  AstRuleDefinition(AstRuleIds.boolLiteral),
  AstRuleDefinition(AstRuleIds.ifCondition),
  AstRuleDefinition(AstRuleIds.collectionClear),
  AstRuleDefinition(AstRuleIds.removeVoidCall),
  AstRuleDefinition(AstRuleIds.swapArguments),
];

/// Creates one [Mutation] per enabled AST rule.
///
/// [firstIndex] is the mutation index used for the first rule and
/// [disabledRules] removes rules from the set. When [index] is given, every
/// rule reads its matches from that one per-file [AstRuleIndex] (pass the
/// index of the file being mutated, see [AstRuleIndex]); otherwise the
/// process-wide parse cache is used.
List<Mutation> createAstMutations({
  int firstIndex = 0,
  Set<String> disabledRules = const {},
  AstRuleIndex? index,
}) {
  final result = <Mutation>[];
  var mutationIndex = firstIndex;
  for (final definition in astRuleDefinitions) {
    if (disabledRules.contains(definition.id)) {
      continue;
    }
    final mutation = Mutation(
      mutationIndex,
      AstPattern(definition.id, index: index),
      id: definition.id,
    );
    mutation.replacements.add(AstReplacement());
    result.add(mutation);
    mutationIndex += 1;
  }
  return result;
}

/// Validates that [source] is syntactically valid Dart.
///
/// Fails closed with a [MutationError] naming [path] and the parse
/// diagnostics when the source cannot be parsed.
void validateDartSource(String path, String source) {
  final result = parseString(content: source, throwIfDiagnostics: false);
  if (result.errors.isEmpty) {
    return;
  }
  throw MutationError(
    _diagnosticsMessage('Cannot parse Dart file "$path"', result.errors),
  );
}

String _diagnosticsMessage(String header, List<Diagnostic> errors) {
  final buffer = StringBuffer(header);
  const limit = 10;
  for (final error in errors.take(limit)) {
    buffer.write('\n  offset ${error.offset}: ${error.message}');
  }
  if (errors.length > limit) {
    buffer.write('\n  ... and ${errors.length - limit} more');
  }
  return buffer.toString();
}

CompilationUnit _parseDart(String source) {
  final result = parseString(content: source, throwIfDiagnostics: false);
  if (result.errors.isNotEmpty) {
    throw MutationError(
      _diagnosticsMessage('Could not parse Dart source', result.errors),
    );
  }
  return result.unit;
}

/// Lazily walks one file once and buckets its matches by AST rule id.
///
/// The syntactic `ast` engine counterpart of `ResolvedAstRuleIndex`: the
/// rules of one file share a single [AstRuleIndex], so the per-file state is
/// carried by the patterns that need it instead of a process-wide cache that
/// the next file overwrites.
class AstRuleIndex {
  AstRuleIndex(this.source);

  /// The exact text of the file; match offsets index into it.
  final String source;

  Map<String, List<AstMatch>>? _byRule;

  /// The matches of every rule of [source], computed on first access.
  Map<String, List<AstMatch>> get matches {
    final cached = _byRule;
    if (cached != null) return cached;
    final collector = _AstMutationCollector(source);
    _parseDart(source).accept(collector);
    return _byRule = collector.matches;
  }

  /// The matches of [ruleId] in [source] (empty when the rule never fires).
  List<AstMatch> forRule(String ruleId) =>
      matches[ruleId] ?? const <AstMatch>[];
}

/// Cache of the last parsed source, so all rules of one file share a walk
/// when no explicit [AstRuleIndex] is supplied.
class _AstParseCache {
  static String? _source;
  static Map<String, List<AstMatch>>? _matches;

  static Map<String, List<AstMatch>> matchesFor(String source) {
    final cachedSource = _source;
    final cachedMatches = _matches;
    if (cachedSource != null &&
        cachedMatches != null &&
        (identical(cachedSource, source) || cachedSource == source)) {
      return cachedMatches;
    }
    final collector = _AstMutationCollector(source);
    _parseDart(source).accept(collector);
    _source = source;
    _matches = collector.matches;
    return collector.matches;
  }
}

/// Clears the static parse cache so a run does not retain the last file's
/// parsed source and matches after it finishes.
void clearAstParseCache() {
  _AstParseCache._source = null;
  _AstParseCache._matches = null;
}

/// A match produced by an AST rule.
///
/// The match carries the exact span in the original source and the text that
/// replaces that span.
class AstMatch implements Match {
  AstMatch(this.pattern, this.input, this.start, this.end, this.replacement);

  @override
  final Pattern pattern;

  @override
  final String input;

  @override
  final int start;

  @override
  final int end;

  /// The text that replaces [start]..[end] in the mutated source.
  final String replacement;

  @override
  int get groupCount => 0;

  @override
  String? group(int group) => group == 0 ? input.substring(start, end) : null;

  @override
  List<String?> groups(List<int> groupIndices) => [
    for (final index in groupIndices) group(index),
  ];

  @override
  String? operator [](int group) => this.group(group);

  @override
  String toString() => 'AstMatch($start..$end -> "$replacement")';
}

/// Applies the replacement carried by an [AstMatch].
class AstReplacement extends Replacement {
  @override
  String replace(String text, Match match) {
    final astMatch = match as AstMatch;
    return text.substring(0, astMatch.start) +
        astMatch.replacement +
        text.substring(astMatch.end);
  }
}

/// A [Pattern] that matches the nodes of one AST rule.
class AstPattern implements Pattern {
  /// Creates the pattern of [ruleId].
  ///
  /// With an [index] the pattern reads the matches of exactly that file's
  /// index, so the rules of different files never share state. Without one
  /// it falls back to the process-wide cache of the last parsed source.
  AstPattern(this.ruleId, {this.index});

  /// The rule whose nodes this pattern matches.
  final String ruleId;

  /// The per-file index this pattern reads from, when one was supplied.
  final AstRuleIndex? index;

  @override
  Iterable<Match> allMatches(String string, [int start = 0]) {
    final index = this.index;
    final matches = (index == null
        ? _AstParseCache.matchesFor(string)
        : index.matches)[ruleId];
    if (matches == null) {
      return const <Match>[];
    }
    if (start == 0) {
      return matches;
    }
    return matches.where((match) => match.start >= start);
  }

  @override
  Match? matchAsPrefix(String string, [int start = 0]) {
    // Matches are not guaranteed to be in source order (the visitor records
    // outer nodes before inner ones), so the first match at or after [start]
    // is not necessarily the one that begins exactly there.
    for (final match in allMatches(string, start)) {
      if (match.start == start) {
        return match;
      }
    }
    return null;
  }

  @override
  String toString() => 'AstPattern($ruleId)';
}

/// Walks a compilation unit and collects the mutations of every AST rule.
///
/// Comments, imports/exports/parts, metadata annotations and string literals
/// are never entered, so they can never produce a mutation.
class _AstMutationCollector extends RecursiveAstVisitor<void> {
  _AstMutationCollector(this.source);

  final String source;
  final Map<String, List<AstMatch>> matches = {};

  void _add(String ruleId, int start, int end, String replacement) {
    matches
        .putIfAbsent(ruleId, () => <AstMatch>[])
        .add(AstMatch(AstPattern(ruleId), source, start, end, replacement));
  }

  String _text(AstNode node) => source.substring(node.offset, node.end);

  // --- non code subtrees are never entered -------------------------------

  @override
  void visitAnnotation(Annotation node) {}

  @override
  void visitComment(Comment node) {}

  @override
  void visitImportDirective(ImportDirective node) {}

  @override
  void visitExportDirective(ExportDirective node) {}

  @override
  void visitPartDirective(PartDirective node) {}

  @override
  void visitPartOfDirective(PartOfDirective node) {}

  @override
  void visitLibraryDirective(LibraryDirective node) {}

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) {}

  @override
  void visitStringInterpolation(StringInterpolation node) {
    for (final element in node.elements) {
      if (element is InterpolationExpression) {
        element.expression.accept(this);
      }
    }
  }

  @override
  void visitAdjacentStrings(AdjacentStrings node) {
    for (final string in node.strings) {
      string.accept(this);
    }
  }

  // --- executable code ---------------------------------------------------

  @override
  void visitBinaryExpression(BinaryExpression node) {
    final operator = node.operator;
    final mutation = _binaryMutation(operator.type);
    if (mutation != null && !_stringOperandBreaks(operator.type, node)) {
      _add(mutation.$1, operator.offset, operator.end, mutation.$2);
    }
    super.visitBinaryExpression(node);
  }

  /// Arithmetic on a `String` operand does not compile after mutation, so
  /// those operators skip string-like operands. Equality, ordering and
  /// logical operators stay valid for any operand type and must mutate.
  static const _arithmeticOps = <TokenType>{
    TokenType.PLUS,
    TokenType.MINUS,
    TokenType.STAR,
    TokenType.SLASH,
    TokenType.TILDE_SLASH,
    TokenType.PERCENT,
  };

  bool _stringOperandBreaks(TokenType type, BinaryExpression node) =>
      _arithmeticOps.contains(type) && _hasStringOperand(node);

  bool _hasStringOperand(BinaryExpression node) =>
      _isStringLike(node.leftOperand) || _isStringLike(node.rightOperand);

  bool _isStringLike(Expression expression) =>
      expression is StringLiteral || expression is AdjacentStrings;

  (String, String)? _binaryMutation(TokenType type) {
    if (type == TokenType.PLUS) {
      return (AstRuleIds.arithAdd, '-');
    }
    if (type == TokenType.MINUS) {
      return (AstRuleIds.arithSub, '+');
    }
    if (type == TokenType.STAR) {
      return (AstRuleIds.arithMul, '/');
    }
    if (type == TokenType.SLASH) {
      return (AstRuleIds.arithDiv, '*');
    }
    if (type == TokenType.TILDE_SLASH) {
      return (AstRuleIds.arithTruncDiv, '%');
    }
    if (type == TokenType.PERCENT) {
      return (AstRuleIds.arithMod, '~/');
    }
    if (type == TokenType.EQ_EQ) {
      return (AstRuleIds.opEq, '!=');
    }
    if (type == TokenType.BANG_EQ) {
      return (AstRuleIds.opNeq, '==');
    }
    if (type == TokenType.LT) {
      return (AstRuleIds.opLt, '<=');
    }
    if (type == TokenType.LT_EQ) {
      return (AstRuleIds.opLeq, '<');
    }
    if (type == TokenType.GT) {
      return (AstRuleIds.opGt, '>=');
    }
    if (type == TokenType.GT_EQ) {
      return (AstRuleIds.opGeq, '>');
    }
    if (type == TokenType.AMPERSAND_AMPERSAND) {
      return (AstRuleIds.logicalAnd, '||');
    }
    if (type == TokenType.BAR_BAR) {
      return (AstRuleIds.logicalOr, '&&');
    }
    return null;
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    final operator = node.operator;
    final type = operator.type;
    if (type == TokenType.PLUS_EQ) {
      _add(AstRuleIds.addAssign, operator.offset, operator.end, '=');
    } else if (type == TokenType.MINUS_EQ) {
      _add(AstRuleIds.subAssign, operator.offset, operator.end, '=');
    } else if (type == TokenType.STAR_EQ) {
      _add(AstRuleIds.mulAssign, operator.offset, operator.end, '=');
    } else if (type == TokenType.SLASH_EQ) {
      _add(AstRuleIds.divAssign, operator.offset, operator.end, '=');
    }
    super.visitAssignmentExpression(node);
  }

  @override
  void visitBooleanLiteral(BooleanLiteral node) {
    _add(
      AstRuleIds.boolLiteral,
      node.offset,
      node.end,
      node.value ? 'false' : 'true',
    );
    super.visitBooleanLiteral(node);
  }

  @override
  void visitIfStatement(IfStatement node) {
    // `if (x case pattern)` is left alone: replacing the scrutinee would not
    // be type safe. A condition that promotes a type (a null check or a type
    // test, possibly under `&&`/`||`) is left alone too: the mutants would
    // break Dart flow promotion.
    if (node.caseClause == null && !_mayPromoteType(node.expression)) {
      final condition = node.expression;
      final text = _text(condition);
      _add(AstRuleIds.ifCondition, condition.offset, condition.end, '!($text)');
      _add(AstRuleIds.ifCondition, condition.offset, condition.end, 'true');
      _add(AstRuleIds.ifCondition, condition.offset, condition.end, 'false');
    }
    super.visitIfStatement(node);
  }

  @override
  void visitListLiteral(ListLiteral node) {
    if (node.elements.isNotEmpty) {
      _add(
        AstRuleIds.collectionClear,
        node.leftBracket.end,
        node.rightBracket.offset,
        '',
      );
    }
    super.visitListLiteral(node);
  }

  @override
  void visitSetOrMapLiteral(SetOrMapLiteral node) {
    // `{}` is inferred as an empty set in a Set context and as an empty map in
    // a Map context, so clearing both keeps the code valid. An untyped set
    // literal with no fixed Set/Map context would silently change type
    // (`Set<int>` to `Map<dynamic, dynamic>`), so it is left alone.
    final isMap = node.elements.any((element) => element is MapLiteralEntry);
    if (node.elements.isNotEmpty &&
        (isMap || node.typeArguments != null || _hasSetContext(node))) {
      _add(
        AstRuleIds.collectionClear,
        node.leftBracket.end,
        node.rightBracket.offset,
        '',
      );
    }
    super.visitSetOrMapLiteral(node);
  }

  @override
  void visitExpressionStatement(ExpressionStatement node) {
    final expression = node.expression;
    final awaited = expression is AwaitExpression
        ? expression.expression
        : expression;
    if (node.parent is Block &&
        node.semicolon != null &&
        (awaited is MethodInvocation ||
            awaited is FunctionExpressionInvocation)) {
      _add(AstRuleIds.removeVoidCall, node.offset, node.end, '');
    }
    super.visitExpressionStatement(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    _addArgumentSwaps(node.argumentList);
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    _addArgumentSwaps(node.argumentList);
    super.visitFunctionExpressionInvocation(node);
  }

  void _addArgumentSwaps(ArgumentList list) {
    final arguments = list.arguments;
    for (var index = 0; index < arguments.length; index++) {
      final first = arguments[index];
      if (first is NamedArgument) continue;
      var secondIndex = -1;
      for (var next = index + 1; next < arguments.length; next++) {
        if (arguments[next] is! NamedArgument) {
          secondIndex = next;
          break;
        }
      }
      if (secondIndex == -1) continue;
      final second = arguments[secondIndex];
      if (_text(first) == _text(second)) continue;
      final namedInBetween = arguments
          .sublist(index + 1, secondIndex)
          .map((argument) => _text(argument))
          .join(', ');
      _add(
        AstRuleIds.swapArguments,
        first.offset,
        second.end,
        namedInBetween.isEmpty
            ? '${_text(second)}, ${_text(first)}'
            : '${_text(second)}, $namedInBetween, ${_text(first)}',
      );
    }
  }

  /// Whether [node] is a set literal in a context that fixes its element type,
  /// so clearing it to `{}` cannot silently change the inferred type from a
  /// `Set` to a `Map<dynamic, dynamic>`.
  bool _hasSetContext(SetOrMapLiteral node) {
    final parent = node.parent;
    if (parent is VariableDeclaration) {
      final list = parent.parent;
      return list is VariableDeclarationList && list.type != null;
    }
    if (parent is ReturnStatement) {
      final returnType = _enclosingReturnType(parent);
      if (returnType == null) return false;
      final text = returnType.toSource().trim();
      return text != 'Object' && text != 'dynamic';
    }
    return false;
  }

  TypeAnnotation? _enclosingReturnType(ReturnStatement statement) {
    for (var node = statement.parent; node != null; node = node.parent) {
      if (node is FunctionDeclaration) return node.returnType;
      if (node is MethodDeclaration) return node.returnType;
    }
    return null;
  }

  /// Whether [condition] can change a variable's static type through flow
  /// promotion (a null check or a type test, possibly under `&&`/`||`), which
  /// a syntactic `if` condition mutation would break.
  bool _mayPromoteType(Expression condition) {
    if (condition is IsExpression) return true;
    if (condition is ParenthesizedExpression) {
      return _mayPromoteType(condition.expression);
    }
    if (condition is PrefixExpression &&
        condition.operator.type == TokenType.BANG) {
      return _mayPromoteType(condition.operand);
    }
    if (condition is BinaryExpression) {
      final operator = condition.operator.type;
      if (operator == TokenType.AMPERSAND_AMPERSAND ||
          operator == TokenType.BAR_BAR) {
        return _mayPromoteType(condition.leftOperand) ||
            _mayPromoteType(condition.rightOperand);
      }
      if ((operator == TokenType.EQ_EQ || operator == TokenType.BANG_EQ) &&
          (condition.leftOperand is NullLiteral ||
              condition.rightOperand is NullLiteral)) {
        return true;
      }
    }
    return false;
  }
}
