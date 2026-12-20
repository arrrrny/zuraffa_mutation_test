# Feature: Scope the mutant cache environment digest via the import graph

**Feature ID**: 007-cache-digest-scope
**Issue**: arrrrny/zuraffa_mutation_test#33
**Priority**: P1

## Problem

`createCacheEnvironment` hashes every file under `lib/` and `test/` into one
global `CacheEnvironment.digest`, and every cache key and journal entry
carries it. Editing one line of one file therefore wipes the whole mutant
cache, even for mutants whose observable behavior cannot have changed. On
`zuraffa_core` (152 scoped files, 3,684 mutants, 172 test files) that turns
every PR loop into a full re-run.

## Goal

When import-graph test selection is active, derive a **per-file** cache
environment from the graph that the `--select-tests=imports` engine already
builds, and fall back to the conservative full-tree digest whenever
completeness cannot be proven.

## Requirements

- FR-1 `ImportGraph.transitiveDependencies(file)` returns the sorted forward
  closure (imports, exports, parts) of a project file, excluding the file.
- FR-2 `ImportGraph.hasUnresolvedDependencies(file)` is true when the file is
  not part of the graph or any file in its closure imports a file that does
  not exist (missing generated file, unknown uri).
- FR-3 `TestSelectionEngine.cacheScopeFor(command, file)` returns
  `{dependencies, tests}` for a mutation in `file` — dependencies = FR-1,
  tests = impacted tests (incl. always-run) **plus their own transitive
  closure** so a shared `test/helpers` edit still invalidates — or null when
  the command is not a dart/flutter test command, its selection is not
  `imports`, FR-2 is true, an always-run pattern matches no known test file,
  or an impacted test has unresolved dependencies.
- FR-4 `CacheEnvironment.scopedTo(dependencies:, tests:)` derives a per-file
  environment that keeps the global inputs (`commands`, `sdk`, `tool`,
  `coverage`, `project` = pubspec/lock/dart_test.yaml) and replaces only the
  two tree digests.
- FR-5 `MutantSession(environmentFor:)` resolves the environment per mutated
  file for both the journal (`ResumeEntry.environment`) and the cache key;
  `null` keeps today's global behavior.
- FR-6 `MutationTest` scopes only when **every** command qualifies
  (test command + `imports`); otherwise it uses the global environment and
  says so in verbose output. Per-file environments are memoized per run.
- FR-7 `--select-tests=none` (the default) is byte-for-byte the previous
  behavior: same global digest, same keys.

## Acceptance criteria

- A1 Changing an unrelated file in `lib/` or `test/` does not invalidate
  cached verdicts for files whose closure is unchanged (selection `imports`).
- A2 Changing a transitive dependency, an impacted test (or its helpers),
  `pubspec.lock`, the test command, SDK or tool version does invalidate.
- A3 `--select-tests=none` keeps the full-tree digest.
- A4 Unit tests cover: hit on unrelated edit, miss on dependency edit, miss
  on impacted test edit, fallback with `none`, fallback on unresolved
  dependency / empty always-run glob, closure helper, per-file digest
  stability.

## Out of scope

- Producing per-test coverage data (003 Part B consumes an index).
- Changing the mutant identity (`mutantId`) or the journal format.
