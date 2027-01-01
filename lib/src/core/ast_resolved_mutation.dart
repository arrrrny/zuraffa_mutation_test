// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context.dart';
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/dart/element/type_provider.dart';
import 'package:analyzer/dart/element/type_system.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:path/path.dart' as p;
import 'package:zuraffa_mutation_test/src/core/ast_mutation.dart';
import 'package:zuraffa_mutation_test/src/core/errors.dart';
export 'package:zuraffa_mutation_test/src/core/mutation.dart';

/// Type-resolved mutation engine (issue #141).
///
/// Reuses [astRuleDefinitions] and their stable rule ids, but resolves every
/// compilation unit through an [AnalysisContextCollection] for [projectRoot]
/// so mutants are filtered with static types: `String + String`,
/// `List + List` and mismatched argument swaps are never emitted, `*` only
/// becomes `/` where the context accepts a `double`, and a collection literal
/// is cleared to an empty literal that carries the resolved element type.
///
/// One instance serves one run: [mutationsForFile] reuses the single
/// [AnalysisContextCollection] across all files of the run and [dispose] frees
/// it. Resolution is async (analyzer 14), pattern matching over an already
/// resolved unit is synchronous.
class ResolvedAstEngine {
  final String projectRoot;

  final AnalysisContextCollection _contexts;

  final Map<String, ResolvedUnitResult> _unitCache = {};

  ResolvedAstEngine(String projectRoot)
    : projectRoot = projectRoot,
      _contexts = AnalysisContextCollection(
        includedPaths: [p.normalize(p.absolute(projectRoot))],
      );

  /// Resolves [path] inside the run's analysis context, caching the result.
  ///
  /// Throws a [MutationError] when the file cannot be resolved or still
  /// carries analysis errors: a file the analyzer cannot clean is not one the
  /// type guards can reason about, so the engine fails closed.
  Future<ResolvedUnitResult> resolve(String path) async {
    final absolutePath = p.normalize(
      p.isAbsolute(path) ? path : p.absolute(projectRoot, path),
    );
    final cached = _unitCache[absolutePath];
    if (cached != null) return cached;

    final AnalysisContext context;
    try {
      context = _contexts.contextFor(absolutePath);
    } catch (error) {
      throw MutationError(
        'File "$absolutePath" is not in the ast-resolved analysis context: $error',
      );
    }

    final SomeResolvedUnitResult result;
    try {
      result = await context.currentSession.getResolvedUnit(absolutePath);
    } catch (error) {
      throw MutationError(
        'Could not resolve "$absolutePath" for the ast-resolved engine: $error',
      );
    }
    if (result is! ResolvedUnitResult) {
      throw MutationError(
        'Could not resolve "$absolutePath" for the ast-resolved engine '
        '(no resolved unit was produced).',
      );
    }
    final errorCount = result.diagnostics
        .where((diagnostic) => diagnostic.severity == Severity.error)
        .length;
    if (errorCount > 0) {
      throw MutationError(
        'File "$absolutePath" does not resolve cleanly for the ast-resolved '
        'engine ($errorCount error(s)); refusing to emit type-unsafe mutants.',
      );
    }
    _unitCache[absolutePath] = result;
    return result;
  }

  /// The type-resolved mutations of [path]: one [Mutation] per enabled AST
  /// rule, each carrying a [ResolvedAstPattern] bound to the resolved unit.
  Future<List<Mutation>> mutationsForFile(
    String path, {
    Set<String> disabledRules = const {},
  }) async {
    final absolutePath = p.normalize(
      p.isAbsolute(path) ? path : p.absolute(projectRoot, path),
    );
    final unit = await resolve(absolutePath);
    final source = await File(absolutePath).readAsString();

    final ruleIndex = ResolvedAstRuleIndex(unit, source);
    final result = <Mutation>[];
    var index = 0;
    for (final definition in astRuleDefinitions) {
      if (disabledRules.contains(definition.id)) continue;
      final mutation = Mutation(
        index,
        ResolvedAstPattern(unit, source, definition.id, index: ruleIndex),
        id: definition.id,
      );
      mutation.replacements.add(AstReplacement());
      result.add(mutation);
      index += 1;
    }
    return result;
  }

  /// Stops the analysis contexts and frees their resources.
  Future<void> dispose() => _contexts.dispose();
}

/// Lazily walks [unit] once and buckets matches by AST rule id so every
/// [ResolvedAstPattern] for the same file reuses the single traversal.
class ResolvedAstRuleIndex {
  ResolvedAstRuleIndex(this.unit, this.source);

  final ResolvedUnitResult unit;
  final String source;
  Map<String, List<AstMatch>>? _byRule;

  Map<String, List<AstMatch>> get matches {
    final cached = _byRule;
    if (cached != null) return cached;
    final collector = _ResolvedCollector(source, unit);
    unit.unit.accept(collector);
    return _byRule = collector.matches;
  }

  List<AstMatch> forRule(String ruleId) =>
      matches[ruleId] ?? const <AstMatch>[];
}

/// A [Pattern] yielding the type-filtered matches of one AST rule for one
/// already-resolved file.
///
/// The resolved unit and the source text are captured when the mutations are
/// built, so matching stays synchronous (the [MutationIterator] calls
/// [Pattern.allMatches] directly). The pattern is only ever used with the
/// source of the file it was built for.
class ResolvedAstPattern implements Pattern {
  final ResolvedUnitResult unit;

  /// The exact text of the resolved file; offsets of [unit] index into it.
  final String source;

  /// The rule whose matches this pattern yields.
  final String ruleId;

  final ResolvedAstRuleIndex _index;

  ResolvedAstPattern(
    this.unit,
    this.source,
    this.ruleId, {
    ResolvedAstRuleIndex? index,
  }) : _index = index ?? ResolvedAstRuleIndex(unit, source);

  ResolvedAstRuleIndex get ruleIndex => _index;

  @override
  Iterable<Match> allMatches(String string, [int start = 0]) {
    final matches = _index.forRule(ruleId);
    if (start == 0) return matches;
    return matches.where((match) => match.start >= start);
  }

  @override
  Match? matchAsPrefix(String string, [int start = 0]) {
    for (final match in allMatches(string, start)) {
      if (match.start == start) return match;
    }
    return null;
  }

  @override
  String toString() => 'ResolvedAstPattern($ruleId)';
}

/// Walks a resolved compilation unit and collects, per rule id, only the
/// mutants that are type safe for the resolved types.
class _ResolvedCollector extends RecursiveAstVisitor<void> {
  _ResolvedCollector(this.source, this.resolved);

  final String source;
  final ResolvedUnitResult resolved;

  TypeSystem get typeSystem => resolved.typeSystem;
  TypeProvider get typeProvider => resolved.typeProvider;

  final Map<String, List<AstMatch>> matches = {};
  final Map<String, AstPattern> _patterns = {};

  void _add(String ruleId, int start, int end, String replacement) {
    final pattern = _patterns.putIfAbsent(ruleId, () => AstPattern(ruleId));
    matches
        .putIfAbsent(ruleId, () => <AstMatch>[])
        .add(AstMatch(pattern, source, start, end, replacement));
  }

  String _text(AstNode node) => source.substring(node.offset, node.end);

  bool _isNum(DartType? type) =>
      type != null && typeSystem.isSubtypeOf(type, typeProvider.numType);

  bool _isInt(DartType? type) => type != null && type == typeProvider.intType;

  bool _isDouble(DartType? type) =>
      type != null && type == typeProvider.doubleType;

  bool _isPrimitiveNum(DartType? type) =>
      type == typeProvider.intType ||
      type == typeProvider.doubleType ||
      type == typeProvider.numType;

  bool _accepts(DartType mutantType, DartType? context) =>
      context != null && typeSystem.isAssignableTo(mutantType, context);

  /// `int / int` and `num / num` yield `double`/`num`; any `double` operand
  /// yields `double`.
  DartType _divisionResultType(DartType left, DartType right) {
    if (_isDouble(left) || _isDouble(right)) return typeProvider.doubleType;
    if (left == typeProvider.numType || right == typeProvider.numType) {
      return typeProvider.numType;
    }
    return typeProvider.doubleType;
  }

  /// `int * int` yields `int`; any `double` operand yields `double`; `num`
  /// operands yield `num`.
  DartType _multiplicationResultType(DartType left, DartType right) {
    if (_isDouble(left) || _isDouble(right)) return typeProvider.doubleType;
    if (left == typeProvider.numType || right == typeProvider.numType) {
      return typeProvider.numType;
    }
    return typeProvider.intType;
  }

  /// Whether [type] is the dart:core type [name] (`List`, `Set` or `Map`).
  /// The analyzer 14 type provider exposes no list/set/map core getters, so
  /// the collection element is matched by name and library instead.
  bool _isCoreNamed(DartType type, String name) {
    final element = type.element;
    return element is InterfaceElement &&
        element.name == name &&
        element.library.uri.toString() == 'dart:core';
  }

  static bool _isArithmeticOperator(TokenType type) => switch (type) {
    TokenType.PLUS ||
    TokenType.MINUS ||
    TokenType.STAR ||
    TokenType.SLASH ||
    TokenType.TILDE_SLASH ||
    TokenType.PERCENT => true,
    _ => false,
  };

  static bool _isComparisonOperator(TokenType type) => switch (type) {
    TokenType.EQ_EQ ||
    TokenType.BANG_EQ ||
    TokenType.LT ||
    TokenType.LT_EQ ||
    TokenType.GT ||
    TokenType.GT_EQ => true,
    _ => false,
  };

  static bool _isLogicalOperator(TokenType type) => switch (type) {
    TokenType.AMPERSAND_AMPERSAND || TokenType.BAR_BAR => true,
    _ => false,
  };

  (String, String)? _comparisonMutation(TokenType type) => switch (type) {
    TokenType.EQ_EQ => (AstRuleIds.opEq, '!='),
    TokenType.BANG_EQ => (AstRuleIds.opNeq, '=='),
    TokenType.LT => (AstRuleIds.opLt, '<='),
    TokenType.LT_EQ => (AstRuleIds.opLeq, '<'),
    TokenType.GT => (AstRuleIds.opGt, '>='),
    TokenType.GT_EQ => (AstRuleIds.opGeq, '>'),
    _ => null,
  };

  (String, String)? _logicalMutation(TokenType type) => switch (type) {
    TokenType.AMPERSAND_AMPERSAND => (AstRuleIds.logicalAnd, '||'),
    TokenType.BAR_BAR => (AstRuleIds.logicalOr, '&&'),
    _ => null,
  };

  @override
  void visitBinaryExpression(BinaryExpression node) {
    final operator = node.operator;
    final left = node.leftOperand.staticType;
    final right = node.rightOperand.staticType;

    if (_isArithmeticOperator(operator.type)) {
      // Arithmetic mutants are only emitted when both operands are numbers;
      // anything else (`String + String`, `List + List`, a custom operator)
      // would produce uncompilable code, so the whole node is skipped.
      if (_isNum(left) && _isNum(right)) {
        final context = node.staticType;
        switch (operator.type) {
          case TokenType.PLUS:
            _add(AstRuleIds.arithAdd, operator.offset, operator.end, '-');
          case TokenType.MINUS:
            _add(AstRuleIds.arithSub, operator.offset, operator.end, '+');
          case TokenType.STAR:
            // `* -> /` is only safe where the result type is accepted.
            if (_isPrimitiveNum(left) &&
                _isPrimitiveNum(right) &&
                _accepts(_divisionResultType(left!, right!), context)) {
              _add(AstRuleIds.arithMul, operator.offset, operator.end, '/');
            }
          case TokenType.SLASH:
            // `/ -> *` likewise only where the product is accepted.
            if (_isPrimitiveNum(left) &&
                _isPrimitiveNum(right) &&
                _accepts(_multiplicationResultType(left!, right!), context)) {
              _add(AstRuleIds.arithDiv, operator.offset, operator.end, '*');
            }
          case TokenType.TILDE_SLASH:
          case TokenType.PERCENT:
            // `~/` is integer division; both operands must be `int` for the
            // swap to stay valid (a `double ~/ x` mutant would not compile).
            if (_isInt(left) && _isInt(right)) {
              _add(
                operator.type == TokenType.TILDE_SLASH
                    ? AstRuleIds.arithTruncDiv
                    : AstRuleIds.arithMod,
                operator.offset,
                operator.end,
                operator.type == TokenType.TILDE_SLASH ? '%' : '~/',
              );
            }
          default:
            break;
        }
      }
    } else if (_isComparisonOperator(operator.type)) {
      // Null checks (`x != null`, `x == null`) are not mutated: flipping a
      // null check inverts null-flow-promotion, so e.g. the body of
      // `if (x != null)` would call a method on a possibly-null receiver and
      // the mutant would not compile.
      if (node.leftOperand is! NullLiteral &&
          node.rightOperand is! NullLiteral) {
        final mutation = _comparisonMutation(operator.type);
        if (mutation != null) {
          _add(mutation.$1, operator.offset, operator.end, mutation.$2);
        }
      }
    } else if (_isLogicalOperator(operator.type)) {
      final mutation = _logicalMutation(operator.type);
      if (mutation != null) {
        _add(mutation.$1, operator.offset, operator.end, mutation.$2);
      }
    }
    super.visitBinaryExpression(node);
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
    // Keep #126's flow-promotion guard: a condition that promotes a type (a
    // null check or a type test, possibly under `&&`/`||`) must not be
    // mutated, or the mutants would break promotion.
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
      _addCollectionClear(node.offset, node.end, node.staticType);
    }
    super.visitListLiteral(node);
  }

  @override
  void visitSetOrMapLiteral(SetOrMapLiteral node) {
    if (node.elements.isNotEmpty) {
      _addCollectionClear(node.offset, node.end, node.staticType);
    }
    super.visitSetOrMapLiteral(node);
  }

  /// Clears a collection literal to an empty literal that carries the resolved
  /// type, so `Set<int>` becomes `<int>{}` and `Map<String, int>` becomes
  /// `<String, int>{}` instead of an ambiguous `{}` or a type-drifting `[]`.
  /// Only a concrete `List`/`Set`/`Map` static type is cleared; anything
  /// looser (`Iterable`, `dynamic`, a bare `{}`) is left alone.
  void _addCollectionClear(int start, int end, DartType? staticType) {
    if (staticType is! InterfaceType) return;
    final isList = _isCoreNamed(staticType, 'List');
    final isSet = _isCoreNamed(staticType, 'Set');
    final isMap = _isCoreNamed(staticType, 'Map');
    if (!isList && !isSet && !isMap) return;

    final args = staticType.typeArguments.map((t) => t.getDisplayString());
    final argsText = args.join(', ');
    final String replacement;
    if (isMap || isSet) {
      replacement = '<$argsText>{}';
    } else {
      replacement = args.isEmpty ? '[]' : '<$argsText>[]';
    }
    // Replace the whole literal so the type arguments land outside the brackets.
    _add(AstRuleIds.collectionClear, start, end, replacement);
  }

  @override
  void visitExpressionStatement(ExpressionStatement node) {
    // `await foo();` wraps the call in an AwaitExpression: unwrap it so the
    // void-call rule sees the same statement syntactic ast mode sees.
    final expression = node.expression is AwaitExpression
        ? (node.expression as AwaitExpression).expression
        : node.expression;
    if (node.parent is Block &&
        node.semicolon != null &&
        (expression is MethodInvocation ||
            expression is FunctionExpressionInvocation)) {
      _add(AstRuleIds.removeVoidCall, node.offset, node.end, '');
    }
    super.visitExpressionStatement(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    _addArgumentSwaps(node);
    super.visitMethodInvocation(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    _addArgumentSwaps(node);
    super.visitFunctionExpressionInvocation(node);
  }

  /// Swaps two adjacent positional arguments only when each argument's static
  /// type is assignable to the other parameter's type — a mismatched swap
  /// (`g(1, "hi")` for `g(int, String)`) would not compile.
  void _addArgumentSwaps(InvocationExpression node) {
    final positional = node.argumentList.arguments
        .where((argument) => argument is! NamedArgument)
        .toList();
    final arguments = node.argumentList.arguments;
    final functionType = node.staticInvokeType;
    if (functionType is! FunctionType) return;
    final parameters = functionType.formalParameters
        .where((parameter) => !parameter.isNamed)
        .map((parameter) => parameter.type)
        .toList();
    if (parameters.length < positional.length) return;

    for (var index = 0; index + 1 < positional.length; index++) {
      final first = positional[index];
      final second = positional[index + 1];
      // A named argument between the two swapped positionals would fall inside
      // the replacement range first.offset..second.end and be dropped, which
      // emits an uncompilable mutant — skip the pair (#190 review finding).
      if (arguments
          .sublist(arguments.indexOf(first) + 1, arguments.indexOf(second))
          .any((argument) => argument is NamedArgument)) {
        continue;
      }
      final firstType = first.argumentExpression.staticType;
      final secondType = second.argumentExpression.staticType;
      if (firstType == null || secondType == null) continue;
      if (typeSystem.isAssignableTo(firstType, parameters[index + 1]) &&
          typeSystem.isAssignableTo(secondType, parameters[index])) {
        final firstText = _text(first);
        final secondText = _text(second);
        // Swapping identical arguments is a no-op mutant: it compiles,
        // survives every sweep, and only burns shard time — the syntactic
        // engine carries the same guard (ast_mutation.dart).
        if (firstText == secondText) continue;
        _add(
          AstRuleIds.swapArguments,
          first.offset,
          second.end,
          '$secondText, $firstText',
        );
      }
    }
  }

  /// Whether [condition] can change a variable's static type through flow
  /// promotion (a null check or a type test, possibly under `&&`/`||`), which
  /// a syntactic `if` condition mutation would break — the #126 guard.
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

  // Non-code subtrees are never entered, mirroring the syntactic collector:
  // comments, strings, annotations and directives can never produce a mutant.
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
    // Descend into the interpolation expressions so arithmetic and other
    // rules reach `'$a + $b'` contents exactly like syntactic ast mode.
    for (final element in node.elements) {
      if (element is InterpolationExpression) {
        element.expression.accept(this);
      }
    }
  }

  @override
  void visitAdjacentStrings(AdjacentStrings node) {
    // Adjacent strings concatenate at compile time, so every interpolated
    // expression inside them is real code the sweep must judge — the empty
    // stub silently dropped those mutants (MT-06).
    for (final string in node.strings) {
      string.accept(this);
    }
  }
}
