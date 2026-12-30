// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:convert';
import 'dart:io';

import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/configuration/path_matcher.dart';
import 'package:zuraffa_mutation_test/src/core/ast_mutation.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:zuraffa_mutation_test/src/core/mutant_cache.dart';
import 'package:zuraffa_mutation_test/src/core/mutation.dart';
import 'package:zuraffa_mutation_test/src/core/replacements.dart';
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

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

Configuration createConfiguration(
  MockSystemInteractions system, {
  List<String> commandArguments = const <String>['test'],
}) {
  final configuration = Configuration(system, false);
  configuration.commands.add(
    Command('dart test', 'dart', commandArguments)
      ..expectedReturnValue = 0
      ..timeout = const Duration(seconds: 60)
      ..group = 'test'
      ..directory = '.',
  );
  return configuration;
}

String _digestOf(MockSystemInteractions system, Configuration configuration) {
  return createCacheEnvironment(
    system: system,
    configuration: configuration,
    sdkVersion: 'sdk-1',
    toolVersion: 'tool-1',
  ).digest;
}

CacheEnvironment createEnvironment(
  MockSystemInteractions system, {
  String sdkVersion = 'sdk-1',
  String toolVersion = 'tool-1',
}) {
  return createCacheEnvironment(
    system: system,
    configuration: createConfiguration(system),
    sdkVersion: sdkVersion,
    toolVersion: toolVersion,
  );
}

void main() {
  group('sha256Hex', () {
    test('matches the known test vectors', () {
      expect(
        sha256Hex(''),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        sha256Hex('abc'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        sha256Hex('The quick brown fox jumps over the lazy dog'),
        'd7a8fbb307d7809469ca9abcb0082e4f8d5651e46d3cdb762d02d0bf37c9e592',
      );
    });
  });

  group('CacheEnvironment', () {
    test('changes when the mutation engine changes (E4)', () {
      final system = createSystem();
      final base = createConfiguration(system);
      final other = createConfiguration(system)
        ..engine = MutationEngine.astResolved;
      expect(
        _digestOf(system, base),
        isNot(_digestOf(system, other)),
        reason: 'a stale killed verdict from another engine must not be reused',
      );
    });

    test('changes when analysis_options.yaml changes (E4)', () {
      final systemA = createSystem()
        ..rvFileContents['analysis_options.yaml'] = 'linter:\n  rules: []\n';
      final systemB = createSystem()
        ..rvFileContents['analysis_options.yaml'] =
            'linter:\n  rules: [prefer_const_constructors]\n';
      expect(
        _digestOf(systemA, createConfiguration(systemA)),
        isNot(_digestOf(systemB, createConfiguration(systemB))),
        reason: 'analysis_options.yaml changes how the tests behave',
      );
    });

    test('command argument framing does not collide on spaces (E5)', () {
      final system = createSystem();
      final first = createConfiguration(
        system,
        commandArguments: const <String>['a b', 'c'],
      );
      final second = createConfiguration(
        system,
        commandArguments: const <String>['a', 'b c'],
      );
      expect(
        _digestOf(system, first),
        isNot(_digestOf(system, second)),
        reason: '["a b", "c"] and ["a", "b c"] are different command lines',
      );
    });

    test('is stable for identical inputs', () {
      final system = createSystem();
      expect(
        createEnvironment(system).digest,
        createEnvironment(createSystem()).digest,
      );
    });

    test('changes when a test file changes', () {
      final system = createSystem();
      final before = createEnvironment(system).digest;
      system.rvFileContents['test/a_test.dart'] = 'void main() { changed(); }';
      expect(createEnvironment(system).digest, isNot(before));
    });

    test('changes when an imported dependency changes', () {
      final system = createSystem();
      final before = createEnvironment(system).digest;
      system.rvFileContents['lib/b.dart'] = 'int b() => 3;';
      expect(createEnvironment(system).digest, isNot(before));
    });

    test('changes when the command definition changes', () {
      final system = createSystem();
      final configuration = createConfiguration(system);
      final before = createCacheEnvironment(
        system: system,
        configuration: configuration,
        sdkVersion: 'sdk-1',
        toolVersion: 'tool-1',
      ).digest;
      configuration.commands.first.timeout = const Duration(seconds: 5);
      final afterTimeout = createCacheEnvironment(
        system: system,
        configuration: configuration,
        sdkVersion: 'sdk-1',
        toolVersion: 'tool-1',
      ).digest;
      expect(afterTimeout, isNot(before));
      configuration.commands.first.expectedReturnValue = 1;
      final afterExpected = createCacheEnvironment(
        system: system,
        configuration: configuration,
        sdkVersion: 'sdk-1',
        toolVersion: 'tool-1',
      ).digest;
      expect(afterExpected, isNot(afterTimeout));
    });

    test('changes when the command memory cap changes', () {
      final system = createSystem();
      final configuration = createConfiguration(system);
      final before = _digestOf(system, configuration);
      configuration.commands.first.maxMemoryMb = 512;
      expect(_digestOf(system, configuration), isNot(before));
    });

    test('changes when the command test stall timeout changes, even with a json reporter', () {
      final system = createSystem();
      final configuration = createConfiguration(
        system,
        commandArguments: const ['test', '-r', 'json'],
      );
      final before = _digestOf(system, configuration);
      configuration.commands.first.testStallTimeout = const Duration(
        seconds: 30,
      );
      expect(_digestOf(system, configuration), isNot(before));
    });

    test('changes when the global test selection changes', () {
      final system = createSystem();
      final configuration = createConfiguration(system);
      final before = _digestOf(system, configuration);
      configuration.selectTests = TestSelection.imports;
      expect(_digestOf(system, configuration), isNot(before));
    });

    test('changes when a command test selection overrides the global one', () {
      final system = createSystem();
      final configuration = createConfiguration(system);
      final before = _digestOf(system, configuration);
      configuration.commands.first.selectTests = TestSelection.imports;
      expect(_digestOf(system, configuration), isNot(before));
    });

    test('changes when the untested policy changes', () {
      final system = createSystem();
      final configuration = createConfiguration(system);
      final before = _digestOf(system, configuration);
      configuration.untestedPolicy = UntestedPolicy.skip;
      expect(_digestOf(system, configuration), isNot(before));
    });

    test('changes when the always-run patterns change', () {
      final system = createSystem();
      final configuration = createConfiguration(system);
      final before = _digestOf(system, configuration);
      configuration.alwaysRunTests.add(
        PathMatcher('integration_test/**', true),
      );
      expect(_digestOf(system, configuration), isNot(before));
    });

    test('is stable when always-run patterns are reordered', () {
      final system = createSystem();
      final configuration = createConfiguration(system);
      configuration.alwaysRunTests.addAll(<PathMatcher>[
        PathMatcher('integration_test/**', true),
        PathMatcher('test/b_test.dart', true),
      ]);
      final before = _digestOf(system, configuration);
      configuration.alwaysRunTests
        ..clear()
        ..addAll(<PathMatcher>[
          PathMatcher('test/b_test.dart', true),
          PathMatcher('integration_test/**', true),
        ]);
      expect(_digestOf(system, configuration), before);
    });

    test('changes when the toolchain version changes', () {
      final system = createSystem();
      final before = createEnvironment(system).digest;
      expect(
        createEnvironment(system, sdkVersion: 'sdk-2').digest,
        isNot(before),
      );
      expect(
        createEnvironment(system, toolVersion: 'tool-2').digest,
        isNot(before),
      );
    });

    test('changes when the dependency resolution changes', () {
      final system = createSystem();
      final before = createEnvironment(system).digest;
      system.rvFileContents['pubspec.lock'] = 'packages: []';
      final after = createEnvironment(system).digest;
      expect(after, isNot(before));
      system.rvFileContents['pubspec.lock'] = 'packages: [changed]';
      expect(createEnvironment(system).digest, isNot(after));
    });

    test('changes when the test runner configuration changes', () {
      final system = createSystem();
      final before = createEnvironment(system).digest;
      system.rvFileContents['dart_test.yaml'] = 'concurrency: 2';
      expect(createEnvironment(system).digest, isNot(before));
    });

    test('changes when the coverage input changes', () {
      final system = createSystem();
      system.rvFileContents['coverage/lcov.info'] = 'SF:lib/a.dart';
      final before = createCacheEnvironment(
        system: system,
        configuration: createConfiguration(system),
        coveragePath: 'coverage/lcov.info',
        sdkVersion: 'sdk-1',
        toolVersion: 'tool-1',
      ).digest;
      system.rvFileContents['coverage/lcov.info'] = 'SF:lib/b.dart';
      final after = createCacheEnvironment(
        system: system,
        configuration: createConfiguration(system),
        coveragePath: 'coverage/lcov.info',
        sdkVersion: 'sdk-1',
        toolVersion: 'tool-1',
      ).digest;
      expect(after, isNot(before));
    });
  });

  group('cache keys', () {
    final source = 'int f() { return 1 + 1; }';
    final environment = CacheEnvironment(
      commands: 'commands',
      dependencies: 'dependencies',
      tests: 'tests',
      sdkVersion: 'sdk',
      toolVersion: 'tool',
      coverage: 'none',
    );

    test('are stable for the same mutant and environment', () {
      expect(
        mutantCacheKey(
          file: 'lib/f.dart',
          mutant: mutant(source, '1', '2'),
          environment: environment,
        ),
        mutantCacheKey(
          file: 'lib/f.dart',
          mutant: mutant(source, '1', '2'),
          environment: environment,
        ),
      );
    });

    test('change when the mutated content changes', () {
      expect(
        mutantCacheKey(
          file: 'lib/f.dart',
          mutant: mutant(source, '1', '2'),
          environment: environment,
        ),
        isNot(
          mutantCacheKey(
            file: 'lib/f.dart',
            mutant: mutant(source, '1', '3'),
            environment: environment,
          ),
        ),
      );
    });

    test('change when the environment changes', () {
      final other = CacheEnvironment(
        commands: 'commands',
        dependencies: 'dependencies',
        tests: 'changed',
        sdkVersion: 'sdk',
        toolVersion: 'tool',
        coverage: 'none',
      );
      expect(
        mutantCacheKey(
          file: 'lib/f.dart',
          mutant: mutant(source, '1', '2'),
          environment: environment,
        ),
        isNot(
          mutantCacheKey(
            file: 'lib/f.dart',
            mutant: mutant(source, '1', '2'),
            environment: other,
          ),
        ),
      );
    });
  });

  group('MutationCache', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('mutant-cache-'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('stores and replays a verdict', () {
      final cache = MutationCache(dir.path);
      expect(cache.lookup('key1'), isNull);
      expect(cache.misses, 1);
      cache.store(
        'key1',
        MutantVerdict(
          TestResult.Detected,
          killingTest: 'test a',
          elapsedMs: 5,
          command: 'dart test',
          group: 'test',
        ),
      );
      final hit = cache.lookup('key1');
      expect(hit, isNotNull);
      expect(hit!.result, TestResult.Detected);
      expect(hit.killingTest, 'test a');
      expect(hit.elapsedMs, 5);
      expect(hit.command, 'dart test');
      expect(hit.group, 'test');
      expect(cache.hits, 1);
    });

    test('never leaves temporary files behind', () {
      final cache = MutationCache(dir.path);
      cache.store('key1', MutantVerdict(TestResult.Undetected));
      final names = dir
          .listSync()
          .map((entry) => p.basename(entry.path))
          .toList();
      expect(names.where((name) => name.endsWith('.tmp')), isEmpty);
      expect(names, contains('key1.json'));
    });

    test('leaves no temporary file when the rename fails', () {
      final cache = MutationCache(dir.path);
      // Make the target path a directory so the rename cannot replace it.
      Directory('${dir.path}/key1.json').createSync();
      expect(
        () => cache.store('key1', MutantVerdict(TestResult.Detected)),
        throwsA(isA<FileSystemException>()),
      );
      final names = dir
          .listSync()
          .map((entry) => p.basename(entry.path))
          .toList();
      expect(
        names.where((name) => name.endsWith('.tmp')),
        isEmpty,
        reason: 'a failed store must not leave its temporary file behind',
      );
    });

    test('ignores corrupt entries instead of crashing', () {
      File('${dir.path}/broken.json').writeAsStringSync('{not json');
      final cache = MutationCache(dir.path);
      expect(cache.lookup('broken'), isNull);
      expect(cache.misses, 1);
    });

    test('ignores entries with a foreign version, key or verdict', () {
      final cache = MutationCache(dir.path);
      void write(Map<String, dynamic> entry) =>
          File('${dir.path}/key1.json').writeAsStringSync(jsonEncode(entry));

      write({'version': 2, 'key': 'key1', 'verdict': 'Detected'});
      expect(cache.lookup('key1'), isNull);

      write({'version': 1, 'key': 'other', 'verdict': 'Detected'});
      expect(cache.lookup('key1'), isNull);

      write({'version': 1, 'key': 'key1', 'verdict': 'bogus'});
      expect(cache.lookup('key1'), isNull);

      write({'version': 1, 'key': 'key1', 'verdict': 'Detected'});
      expect(cache.lookup('key1')!.result, TestResult.Detected);
    });

    test('read only caches never write', () {
      MutationCache(dir.path).store('key1', MutantVerdict(TestResult.Detected));
      final reader = MutationCache(dir.path, readOnly: true);
      expect(reader.lookup('key1')!.result, TestResult.Detected);
      reader.store('key2', MutantVerdict(TestResult.Undetected));
      expect(File('${dir.path}/key2.json').existsSync(), isFalse);
    });
  });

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

  group('MutantVerdict kill fields', () {
    test(
      'round-trips killingTestFile and killingTestDurationMs through the cache',
      () {
        final entry = <String, dynamic>{
          'version': 1,
          'key': 'key1',
          'verdict': 'Detected',
          'killingTest': 'kills the mutant',
          'elapsedMs': 7,
          'command': 'dart test',
          'group': 'test',
          'killingTestFile': 'test/fast_test.dart',
          'killingTestDurationMs': 42,
        };
        final dir = Directory.systemTemp.createTempSync('mutant-kill-');
        addTearDown(() => dir.deleteSync(recursive: true));
        final cache = MutationCache(dir.path);
        cache.store('key1', MutantVerdict.fromJson(entry));
        final hit = cache.lookup('key1')!;
        expect(hit.toJson()['killingTestFile'], 'test/fast_test.dart');
        expect(hit.toJson()['killingTestDurationMs'], 42);
      },
    );

    test('parses a legacy version:1 entry that omits both kill fields', () {
      final legacy = <String, dynamic>{
        'version': 1,
        'key': 'key1',
        'verdict': 'Detected',
        'killingTest': 'old killer',
        'elapsedMs': 3,
        'command': 'dart test',
        'group': 'test',
      };
      final verdict = MutantVerdict.fromJson(legacy);
      expect(verdict.result, TestResult.Detected);
      expect(verdict.killingTest, 'old killer');
      final out = verdict.toJson();
      expect(out['killingTestFile'], isNull);
      expect(out['killingTestDurationMs'], isNull);
    });
  });
}
