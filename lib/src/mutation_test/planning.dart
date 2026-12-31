// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

part of '../mutation_test.dart';

extension _MutationTestPlanning on MutationTest {
  /// Materializes the mutants of [data] in canonical order.
  ///
  /// [skip] and [limit] select the slice of this file's mutations to run
  /// (shard support); the default materializes all.
  Future<List<_MutantTask>> _materializeMutations(
    MutationData data, {
    int skip = 0,
    int? limit,
  }) async {
    final tasks = <_MutantTask>[];
    var seen = 0;
    final end = limit == null ? null : skip + limit;
    final exclusions = textExclusionsFor(
      data.configuration.exclusions,
      data.contents,
      data.filename.path,
      data.configuration.engine,
    );
    final index = FileMutationIndex(
      data.contents,
      data.filename.whitelist,
      exclusions,
    );
    for (final mutation in await _activeMutations(data)) {
      data.results.system.verboseWriteLine('Pattern: ${mutation.pattern}');
      try {
        for (final mutated in mutation.allMutations(
          data.contents,
          data.filename.whitelist,
          exclusions,
          index: index,
        )) {
          if (end != null && seen >= end) {
            return tasks;
          }
          final inSlice = end == null || seen >= skip;
          seen += 1;
          if (!inSlice) {
            continue;
          }
          data.results.system.verboseWriteLine('${mutated.line}');
          tasks.add(_MutantTask(mutated));
        }
      } catch (e) {
        throw _mutationProcessingError(data.filename.path, mutation, e);
      }
    }
    return tasks;
  }

  /// Materializes the [planned] mutants of [data] in canonical order, replaying
  /// each from its stored match — the filtered plan, so the parallel path
  /// never re-materializes mutants that the plan excluded (e.g. inside string
  /// literals). Slicing matches `_doPlannedTests`.
  List<_MutantTask> _plannedTasks(
    MutationData data,
    List<_PlannedMutant> planned,
    LineIndex? lineIndex, {
    int skip = 0,
    int? limit,
  }) {
    final tasks = <_MutantTask>[];
    final start = skip.clamp(0, planned.length);
    final end = limit == null
        ? planned.length
        : (skip + limit).clamp(0, planned.length);
    for (var i = start; i < end; i++) {
      final mutated = planned[i].replay(data.contents, lineIndex);
      data.results.system.verboseWriteLine('${mutated.line}');
      tasks.add(_MutantTask(mutated));
    }
    return tasks;
  }

  /// Collects every mutant of the current file, in the same deterministic
  /// order the classic path visits them.
  Future<List<MutatedCode>> _collectMutants(
    MutationData data, [
    List<_PlannedMutant>? planned,
    LineIndex? lineIndex,
  ]) async {
    if (planned != null) {
      return [for (final p in planned) p.replay(data.contents, lineIndex)];
    }
    final exclusions = textExclusionsFor(
      data.configuration.exclusions,
      data.contents,
      data.filename.path,
      data.configuration.engine,
    );
    final index = FileMutationIndex(
      data.contents,
      data.filename.whitelist,
      exclusions,
    );
    final mutants = <MutatedCode>[];
    for (final mutation in await _activeMutations(data)) {
      data.results.system.verboseWriteLine('Pattern: ${mutation.pattern}');
      try {
        for (final m in mutation.allMutations(
          data.contents,
          data.filename.whitelist,
          exclusions,
          index: index,
        )) {
          data.results.system.verboseWriteLine('${m.line}');
          mutants.add(m);
        }
      } catch (e) {
        var errorText =
            'There was an error while processing file "${data.filename.path}" with pattern ';
        if (mutation.id != null) {
          errorText += '(id: "${mutation.id}") ';
        }
        throw MutationError(
          '$errorText"${mutation.pattern}"\n\n $e \n\n Rerun with -v to see a more detailed report.',
        );
      }
    }
    return mutants;
  }
}

/// One planned mutant: the match and replacement variant discovered during
/// planning, enough to rebuild its [MutatedCode] without rescanning the file.
class _PlannedMutant {
  final Mutation mutation;
  final Match match;
  final int replacementIndex;

  const _PlannedMutant(this.mutation, this.match, this.replacementIndex);

  MutatedCode replay(String source, [LineIndex? lineIndex]) {
    final mutatedText = mutation.replacements[replacementIndex].replace(
      source,
      match,
    );
    final line = createMutatedLine(
      match.start,
      match.end,
      source,
      mutatedText,
      mutation,
      lineIndex: lineIndex,
    );
    line.replacementIndex = replacementIndex;
    return MutatedCode(
      mutatedText,
      line,
      start: match.start,
      end: match.end,
      match: match,
    );
  }
}

/// A file visited by [MutationTest.plan]: its parsed configuration, the source
/// read once, and the ordered mutants discovered from it.
class _PlannedFile {
  final MutationData data;
  final TargetFile target;
  final String source;
  final List<_PlannedMutant> mutants;
  final LineIndex lineIndex;

  const _PlannedFile(
    this.data,
    this.target,
    this.source,
    this.mutants,
    this.lineIndex,
  );
}
