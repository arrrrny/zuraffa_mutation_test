// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

part 'schema/engine.dart';
part 'schema/syntax_helpers.dart';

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
