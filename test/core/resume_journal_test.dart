// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:test/test.dart';

import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:zuraffa_mutation_test/src/core/mutant_cache.dart';
import 'package:zuraffa_mutation_test/src/core/mutation.dart';
import 'package:zuraffa_mutation_test/src/core/replacements.dart';
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';

import 'mock_system_interactions.dart';

/// Builds the single mutant that replaces [pattern] with [replacement].
MutatedCode mutant(String source, String pattern, String replacement) {
  final mutation = Mutation(0, pattern);
  mutation.replacements.add(LiteralReplacement(replacement));
  return mutation.allMutations(source, [], []).first;
}

MockSystemInteractions createSystem() {
  final system = MockSystemInteractions();
  system.useRealFileSystem = false;
  system.rvDirectories = {'lib', 'test'};
  system.rvDirectoryContents = {
    'lib': ['lib/a.dart', 'lib/b.dart'],
    'test': ['test/a_test.dart'],
  };
  system.rvFileContents['lib/a.dart'] = 'int a() => 1;';
  system.rvFileContents['lib/b.dart'] = 'int b() => 2;';
  system.rvFileContents['test/a_test.dart'] = 'void main() {}';
  return system;
}

void main() {
  group('ResumeJournal', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('mutant-journal-'));
    tearDown(() => dir.deleteSync(recursive: true));

    ResumeEntry entry(String id, {String verdict = 'Undetected'}) {
      return ResumeEntry(
        id: id,
        file: 'lib/f.dart',
        fileHash: 'hash',
        environment: 'env',
        verdict: MutantVerdict(
          TestResult.values.firstWhere((value) => value.name == verdict),
        ),
      );
    }

    test('appends one NDJSON record per completed mutant', () {
      final path = '${dir.path}/checkpoint.ndjson';
      final journal = ResumeJournal.open(path);
      journal.append(entry('a'));
      journal.append(entry('b', verdict: 'Detected'));
      journal.close();
      final lines = File(path)
          .readAsLinesSync()
          .where((l) => l.isNotEmpty)
          .toList();
      expect(lines.length, 2);
      final entries = ResumeJournal.readEntries(path);
      expect(entries.keys, containsAll(['a', 'b']));
      expect(entries['b']!.verdict.result, TestResult.Detected);
    });

    test('ignores a truncated final line after a crash', () {
      final path = '${dir.path}/checkpoint.ndjson';
      final journal = ResumeJournal.open(path);
      journal.append(entry('a'));
      journal.close();
      File(path).writeAsStringSync('{"id":"b","file"', mode: FileMode.append);
      final entries = ResumeJournal.readEntries(path);
      expect(entries.keys, ['a']);
    });

    test('the last record wins for a repeated id', () {
      final path = '${dir.path}/checkpoint.ndjson';
      final journal = ResumeJournal.open(path);
      journal.append(entry('a'));
      journal.append(entry('a', verdict: 'Detected'));
      journal.close();
      final entries = ResumeJournal.readEntries(path);
      expect(entries['a']!.verdict.result, TestResult.Detected);
    });
  });

  group('binary files', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('mutant-binary-'));
    tearDown(() => dir.deleteSync(recursive: true));

    /// A PNG signature followed by bytes that are not valid UTF-8: the shape
    /// of a golden image under test/.
    const png = <int>[
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
      0x00,
      0xFF,
    ];

    String writeTree({List<int> binary = png}) {
      Directory('${dir.path}/lib').createSync();
      final golden = '${dir.path}/test/src/components/goldens/accordion.png';
      Directory(p.dirname(golden)).createSync(recursive: true);
      File('${dir.path}/lib/a.dart').writeAsStringSync('int a() => 1;');
      File(golden).writeAsBytesSync(binary);
      return golden;
    }

    CacheEnvironment environment() {
      final system = SystemInteractions(false, false);
      return createCacheEnvironment(
        system: system,
        configuration: Configuration(system, false),
        dependencyRoots: ['${dir.path}/lib'],
        testRoots: ['${dir.path}/test'],
        environmentFiles: const [],
        sdkVersion: 'sdk-1',
        toolVersion: 'tool-1',
      );
    }

    test('the tree digest hashes them instead of crashing', () {
      writeTree();
      expect(environment().digest, isNotEmpty);
    });

    test('their content contributes to the tree digest', () {
      final golden = writeTree();
      final before = environment().digest;
      File(golden).writeAsBytesSync([...png, 0x01]);
      expect(environment().digest, isNot(before));
    });

    test('scopedFilesDigest hashes them instead of crashing', () {
      final golden = writeTree();
      final system = SystemInteractions(false, false);
      final before = scopedFilesDigest(system, [golden]);
      File(golden).writeAsBytesSync([...png, 0x01]);
      expect(scopedFilesDigest(system, [golden]), isNot(before));
    });

    test('the coverage input and environment files hash bytes', () {
      final binary = File('${dir.path}/coverage.bin')..writeAsBytesSync(png);
      final system = SystemInteractions(false, false);
      CacheEnvironment env() => createCacheEnvironment(
        system: system,
        configuration: Configuration(system, false),
        coveragePath: binary.path,
        dependencyRoots: const [],
        testRoots: const [],
        environmentFiles: [binary.path],
        sdkVersion: 'sdk-1',
        toolVersion: 'tool-1',
      );
      final before = env().digest;
      binary.writeAsBytesSync([...png, 0x01]);
      expect(env().digest, isNot(before));
    });
  });

  group('scopedFilesDigest', () {
    test('is order insensitive, deduplicated and content sensitive', () {
      final system = createSystem();
      final first = scopedFilesDigest(system, ['lib/a.dart', 'lib/b.dart']);
      expect(
        scopedFilesDigest(system, ['lib/b.dart', 'lib/a.dart', 'lib/a.dart']),
        first,
        reason: 'the same file set hashes to the same digest in any order',
      );
      system.rvFileContents['lib/a.dart'] = 'int a() => 2;';
      expect(
        scopedFilesDigest(system, ['lib/a.dart', 'lib/b.dart']),
        isNot(first),
        reason: 'a content edit changes the digest',
      );
      expect(
        scopedFilesDigest(system, ['lib/a.dart', 'lib/missing.dart']),
        isNot(scopedFilesDigest(system, ['lib/a.dart'])),
        reason: 'a missing file is recorded as absent, not silently dropped',
      );
    });
  });

  group('MutantSession', () {
    final source = 'int f() { return 1 + 1; }';
    final environment = CacheEnvironment(
      commands: 'commands',
      dependencies: 'dependencies',
      tests: 'tests',
      sdkVersion: 'sdk',
      toolVersion: 'tool',
      coverage: 'none',
    );
    final current = mutant(source, '1', '2');

    Map<String, ResumeEntry> resumedEntries(
      String fileHash, {
      String? environmentDigest,
    }) {
      return {
        mutantId(file: 'lib/f.dart', mutant: current): ResumeEntry(
          id: mutantId(file: 'lib/f.dart', mutant: current),
          file: 'lib/f.dart',
          fileHash: fileHash,
          environment: environmentDigest ?? environment.digest,
          verdict: MutantVerdict(TestResult.Detected),
        ),
      };
    }

    test(
      'scopedTo depends only on its two inputs and keeps the global parts',
      () {
        final first = environment.scopedTo(
          dependencies: 'dep-1',
          tests: 'tests-1',
        );
        final same = environment.scopedTo(
          dependencies: 'dep-1',
          tests: 'tests-1',
        );
        expect(first.digest, same.digest);
        expect(first.digest, isNot(environment.digest));
        expect(first.commands, environment.commands);
        expect(first.sdkVersion, environment.sdkVersion);
        expect(first.toolVersion, environment.toolVersion);
        expect(first.coverage, environment.coverage);
        expect(first.project, environment.project);
        expect(
          first.scopedTo(dependencies: 'dep-2', tests: 'tests-1').digest,
          isNot(first.digest),
        );
        expect(
          first.scopedTo(dependencies: 'dep-1', tests: 'tests-2').digest,
          isNot(first.digest),
        );
      },
    );

    test('environmentFor hits across an unrelated global change, misses on a per-file change', () {
      final dir = Directory.systemTemp.createTempSync('mutant-scoped-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final cache = MutationCache(dir.path);
      final writer = MutantSession(
        environment: environment,
        cache: cache,
        environmentFor: (_) =>
            environment.scopedTo(dependencies: 'dep-1', tests: 'tests-1'),
      );
      writer.record(
        file: 'lib/f.dart',
        sourceHash: sha256Hex(source),
        mutant: current,
        verdict: MutantVerdict(TestResult.Detected),
      );

      final unrelated = CacheEnvironment(
        commands: 'commands',
        dependencies: 'unrelated-change',
        tests: 'tests',
        sdkVersion: 'sdk',
        toolVersion: 'tool',
        coverage: 'none',
      );
      final reader = MutantSession(
        environment: unrelated,
        cache: cache,
        environmentFor: (_) =>
            unrelated.scopedTo(dependencies: 'dep-1', tests: 'tests-1'),
      );
      expect(
        reader.lookup(
          file: 'lib/f.dart',
          sourceHash: sha256Hex(source),
          mutant: current,
        ),
        isNotNull,
        reason: 'the global digest changed but the file scope did not',
      );

      final changed = MutantSession(
        environment: environment,
        cache: cache,
        environmentFor: (_) =>
            environment.scopedTo(dependencies: 'dep-2', tests: 'tests-1'),
      );
      expect(
        changed.lookup(
          file: 'lib/f.dart',
          sourceHash: sha256Hex(source),
          mutant: current,
        ),
        isNull,
      );
    });

    test(
      'a null resolver keeps the global digest for the journal and the cache',
      () {
        final session = MutantSession(
          environment: environment,
          resumed: resumedEntries(sha256Hex(source)),
        );
        expect(
          session.lookup(
            file: 'lib/f.dart',
            sourceHash: sha256Hex(source),
            mutant: current,
          ),
          isNotNull,
        );
        final scoped = MutantSession(
          environment: environment,
          resumed: resumedEntries(sha256Hex(source)),
          environmentFor: (_) =>
              environment.scopedTo(dependencies: 'dep-1', tests: 'tests-1'),
        );
        expect(
          scoped.lookup(
            file: 'lib/f.dart',
            sourceHash: sha256Hex(source),
            mutant: current,
          ),
          isNull,
          reason: 'the journal entry carries the global digest',
        );
      },
    );

    test('replays journal entries for unchanged files', () {
      final dir = Directory.systemTemp.createTempSync('mutant-resume-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final journal = ResumeJournal.open('${dir.path}/journal.ndjson');
      addTearDown(journal.close);
      final session = MutantSession(
        environment: environment,
        journal: journal,
        resumed: resumedEntries(sha256Hex(source)),
      );
      final replay = session.lookup(
        file: 'lib/f.dart',
        sourceHash: sha256Hex(source),
        mutant: current,
      );
      expect(replay, isNotNull);
      expect(replay!.fromResume, isTrue);
      expect(replay.verdict.result, TestResult.Detected);
      expect(journal.skipped, 1);
    });

    test('rejects journal entries when the source file changed', () {
      final session = MutantSession(
        environment: environment,
        resumed: resumedEntries(sha256Hex(source)),
      );
      expect(
        session.lookup(
          file: 'lib/f.dart',
          sourceHash: sha256Hex('$source // changed'),
          mutant: current,
        ),
        isNull,
      );
    });

    test('rejects journal entries when the environment changed', () {
      final session = MutantSession(
        environment: environment,
        resumed: resumedEntries(sha256Hex(source), environmentDigest: 'other'),
      );
      expect(
        session.lookup(
          file: 'lib/f.dart',
          sourceHash: sha256Hex(source),
          mutant: current,
        ),
        isNull,
      );
    });

    test('records executed mutants in the journal and the cache', () {
      final dir = Directory.systemTemp.createTempSync('mutant-session-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final journal = ResumeJournal.open('${dir.path}/journal.ndjson');
      final cache = MutationCache(dir.path);
      final session = MutantSession(
        environment: environment,
        journal: journal,
        cache: cache,
      );
      expect(
        session.lookup(
          file: 'lib/f.dart',
          sourceHash: sha256Hex(source),
          mutant: current,
        ),
        isNull,
      );
      expect(cache.misses, 1);
      session.record(
        file: 'lib/f.dart',
        sourceHash: sha256Hex(source),
        mutant: current,
        verdict: MutantVerdict(TestResult.Undetected),
      );
      journal.close();
      expect(ResumeJournal.readEntries('${dir.path}/journal.ndjson').length, 1);
      final replay = MutationCache(dir.path).lookup(
        mutantCacheKey(
          file: 'lib/f.dart',
          mutant: current,
          environment: environment,
        ),
      );
      expect(replay!.result, TestResult.Undetected);
    });

    test('a Timeout verdict is journaled but not cached', () {
      final dir = Directory.systemTemp.createTempSync('mutant-timeout-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final journal = ResumeJournal.open('${dir.path}/journal.ndjson');
      final cache = MutationCache(dir.path);
      final session = MutantSession(
        environment: environment,
        journal: journal,
        cache: cache,
      );
      session.record(
        file: 'lib/f.dart',
        sourceHash: sha256Hex(source),
        mutant: current,
        verdict: MutantVerdict(TestResult.Timeout),
      );
      journal.close();
      // The journal still records the timed-out mutant, so a resumed sweep
      // does not re-hang on it...
      final entries = ResumeJournal.readEntries('${dir.path}/journal.ndjson');
      expect(entries.length, 1);
      expect(entries.values.single.verdict.result, TestResult.Timeout);
      // ...but the persistent cache must not hold it.
      expect(
        cache.lookup(
          mutantCacheKey(
            file: 'lib/f.dart',
            mutant: current,
            environment: environment,
          ),
        ),
        isNull,
        reason: 'a transient Timeout verdict must not poison the cache',
      );
      expect(
        dir.listSync().where((e) => p.basename(e.path).endsWith('.tmp')),
        isEmpty,
      );
    });

    test('Detected and Undetected verdicts are still journaled and cached', () {
      final dir = Directory.systemTemp.createTempSync('mutant-session-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final journal = ResumeJournal.open('${dir.path}/journal.ndjson');
      final cache = MutationCache(dir.path);
      final session = MutantSession(
        environment: environment,
        journal: journal,
        cache: cache,
      );
      final undetected = mutant(source, '1', '3');
      session.record(
        file: 'lib/f.dart',
        sourceHash: sha256Hex(source),
        mutant: current,
        verdict: MutantVerdict(TestResult.Detected),
      );
      session.record(
        file: 'lib/f.dart',
        sourceHash: sha256Hex(source),
        mutant: undetected,
        verdict: MutantVerdict(TestResult.Undetected),
      );
      journal.close();
      final entries = ResumeJournal.readEntries('${dir.path}/journal.ndjson');
      expect(entries.length, 2);
      expect(
        entries.values.map((entry) => entry.verdict.result),
        containsAll([TestResult.Detected, TestResult.Undetected]),
      );
      final reader = MutationCache(dir.path);
      for (final mutant in [current, undetected]) {
        expect(
          reader.lookup(
            mutantCacheKey(
              file: 'lib/f.dart',
              mutant: mutant,
              environment: environment,
            ),
          ),
          isNotNull,
          reason: 'Detected and Undetected verdicts must stay cached',
        );
      }
    });
  });
}
