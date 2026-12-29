// Copyright 2026, domohuhn.
// License: BSD-3-Clause.
// See LICENSE for the full text.

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:zuraffa_mutation_test/src/core/range.dart';

/// Returns the char ranges of the regions of [source] that are NOT executable
/// code: string literals (their literal text, but not the expressions inside
/// `${}`) and adjacent strings.
///
/// The text engine's rules are plain regular expressions over the raw source,
/// so they match operator characters anywhere — including inside string
/// literals, where those characters are data, not arithmetic. Mutating them
/// produces meaningless mutants that the suite may not kill (or that kill
/// nothing), surfacing as false `undetected` (issue #2635). The AST engine
/// already skips these regions; this reproduces the same skip for the text
/// engine so both engines agree.
///
/// Interpolation *expressions* are deliberately not excluded: arithmetic there
/// is real code and must stay mutable. Only the literal text segments around
/// `${...}` are excluded. Comments are excluded separately by the builtin rules
/// (`//` to end of line, `/* ... */`), which already skip them.
List<Range> dartNonCodeRanges(String source) {
  final ranges = <Range>[];
  void add(int start, int end) {
    if (end > start) ranges.add(CharRange(start, end));
  }

  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  unit.accept(_NonCodeCollector(add));
  return ranges;
}

class _NonCodeCollector extends RecursiveAstVisitor<void> {
  _NonCodeCollector(this._add);

  final void Function(int start, int end) _add;

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) =>
      _add(node.offset, node.end);

  @override
  void visitAdjacentStrings(AdjacentStrings node) {
    for (final string in node.strings) {
      string.accept(this);
    }
  }

  @override
  void visitStringInterpolation(StringInterpolation node) {
    for (final element in node.elements) {
      if (element is InterpolationString) {
        // The literal text around `${...}`.
        _add(element.offset, element.end);
      } else if (element is Expression) {
        // Keep traversing so nested literals inside `${}` are excluded too,
        // but do not exclude the expression itself.
        element.accept(this);
      }
    }
  }
}
