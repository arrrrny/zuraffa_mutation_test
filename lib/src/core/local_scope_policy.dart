// Copyright 2026, arrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/errors.dart';

/// The execution context one invocation declares for this run only.
enum MutationRunContext { local, hosted }

/// Why an invocation may execute its requested scope.
enum MutationScopeAuthorization { changed, explicitFull, hosted }

/// The immutable scope authorization for one invocation.
class MutationScopeDecision {
  MutationScopeDecision._(this.authorization, Set<String> changedFiles)
    : changedFiles = Set.unmodifiable(changedFiles);

  MutationScopeDecision.changed(Set<String> changedFiles)
    : this._(MutationScopeAuthorization.changed, changedFiles);

  static final explicitFull = MutationScopeDecision._(
    MutationScopeAuthorization.explicitFull,
    <String>{},
  );

  static final hosted = MutationScopeDecision._(
    MutationScopeAuthorization.hosted,
    <String>{},
  );

  final MutationScopeAuthorization authorization;
  final Set<String> changedFiles;
}

/// Resolves execution scope before a mutation run starts.
abstract interface class MutationScopePolicy {
  Future<MutationScopeDecision> authorize({
    required MutationRunContext context,
    required bool allowLocalFull,
    required String? changedSince,
    required String projectRoot,
  });

  void restrictToChangedFiles(
    Configuration configuration,
    Set<String> changedFiles, {
    required String projectRoot,
  });
}

/// Git-backed local scope authorization. No repository setting can supply
/// consent: only arguments from this invocation participate in the decision.
final class GitMutationScopePolicy implements MutationScopePolicy {
  const GitMutationScopePolicy();

  /// The one refusal text shared by the authorization and process guards.
  static const localFullRefusal =
      'Local mutation is changed-scope by default. Pass --changed-since <ref> '
      'for a Git-proven changed slice, or --allow-local-full to explicitly '
      'permit this full local run. Hosted CI needs neither option.';

  @override
  Future<MutationScopeDecision> authorize({
    required MutationRunContext context,
    required bool allowLocalFull,
    required String? changedSince,
    required String projectRoot,
  }) async {
    if (changedSince != null) {
      if (allowLocalFull) {
        throw MutationError(
          '--allow-local-full and --changed-since select different scopes; pass one',
        );
      }
      return MutationScopeDecision.changed(
        await changedFilesSince(changedSince, projectRoot),
      );
    }
    if (context == MutationRunContext.hosted) {
      return MutationScopeDecision.hosted;
    }
    if (allowLocalFull) {
      return MutationScopeDecision.explicitFull;
    }
    throw MutationError(GitMutationScopePolicy.localFullRefusal);
  }

  @override
  void restrictToChangedFiles(
    Configuration configuration,
    Set<String> changedFiles, {
    required String projectRoot,
  }) {
    final root = p.absolute(projectRoot);
    configuration.files.removeWhere((file) {
      final relative = p.normalize(
        p.isAbsolute(file.path) ? p.relative(file.path, from: root) : file.path,
      );
      return !changedFiles.contains(_normalizeRepoPath(relative));
    });
  }
}

/// Files changed from the merge base of [since] and HEAD through the working
/// tree, including uncommitted tracked edits. Untracked files are included so a
/// newly added source cannot escape its first local changed-scope run.
Future<Set<String>> changedFilesSince(String since, String projectRoot) async {
  if (since.trim().isEmpty || since.startsWith('-')) {
    throw MutationError('--changed-since needs a valid, non-option Git ref');
  }
  final mergeBase = await _git(['merge-base', since, 'HEAD'], projectRoot);
  final from =
      mergeBase.exitCode == 0 && (mergeBase.stdout as String).trim().isNotEmpty
      ? (mergeBase.stdout as String).trim()
      : since;
  // --relative keeps diff paths relative to projectRoot and excludes changes
  // outside it, matching the working-directory-relative configuration paths
  // and `ls-files --others` below when projectRoot is inside the work tree.
  final committed = await _git([
    'diff',
    '--name-only',
    '--relative',
    '$from..HEAD',
    '--',
  ], projectRoot);
  final working = await _git([
    'diff',
    '--name-only',
    '--relative',
    'HEAD',
    '--',
  ], projectRoot);
  final untracked = await _git([
    'ls-files',
    '--others',
    '--exclude-standard',
  ], projectRoot);
  for (final result in [committed, working, untracked]) {
    if (result.exitCode != 0) {
      throw MutationError(
        'Cannot prove the changed scope from "$since": '
        '${(result.stderr as String).trim()}',
      );
    }
  }
  return <String>{
    for (final result in [committed, working, untracked])
      for (final line in (result.stdout as String).split('\n'))
        if (line.trim().isNotEmpty) _normalizeRepoPath(line.trim()),
  };
}

Future<ProcessResult> _git(List<String> arguments, String projectRoot) async {
  try {
    return await Process.run(
      'git',
      arguments,
      workingDirectory: projectRoot,
    ).timeout(const Duration(seconds: 60));
  } on ProcessException catch (error) {
    throw MutationError(
      'Cannot run git to prove changed scope: ${error.message}',
    );
  } on TimeoutException {
    throw MutationError('git timed out while proving changed scope');
  }
}

String _normalizeRepoPath(String path) {
  var normalized = path.replaceAll('\\', '/');
  while (normalized.contains('//')) {
    normalized = normalized.replaceAll('//', '/');
  }
  while (normalized.startsWith('./')) {
    normalized = normalized.substring(2);
  }
  return normalized;
}
