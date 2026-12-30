import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/ast_mutation.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';

import '../core/mock_system_interactions.dart';

void main() {
  late MockSystemInteractions mock;

  setUp(() {
    mock = MockSystemInteractions()..useRealFileSystem = false;
  });

  group('Configuration defaults', () {
    test('initializes expected defaults and preserves dry/projectRoot', () {
      final config = Configuration(mock, false, projectRoot: 'packages/app');

      expect(config.dry, isFalse);
      expect(config.projectRoot, 'packages/app');
      expect(config.defaultCommandTimeout, const Duration(seconds: 600));
      expect(config.selectTests, TestSelection.none);
      expect(config.untestedPolicy, UntestedPolicy.fullSuite);
      expect(config.alwaysRunTests, isEmpty);
      expect(config.failFastTests, isFalse);
      expect(config.engine, MutationEngine.regex);
      expect(config.scopeDecision, isNull);
      expect(config.astMutations, isEmpty);
      expect(config.disabledAstRules, isEmpty);
      expect(config.files, isEmpty);
      expect(config.excludedPaths, isEmpty);
      expect(config.mutations, isEmpty);
      expect(config.commands, isEmpty);
      expect(config.exclusions, isEmpty);
      expect(config.topLevelFound, isFalse);
      expect(config.ratings.initialized, isFalse);
    });
  });

  group('Configuration.inferCommandsIfEmpty', () {
    test('returns early without reading pubspec when commands exist', () {
      mock.rvFileContents['pubspec.yaml'] =
          'dependencies:\n  flutter:\n    sdk: flutter\n';
      final config = Configuration(mock, false);
      config.commands.add(Command('custom test', 'custom', ['test']));

      config.inferCommandsIfEmpty();

      expect(config.commands, hasLength(1));
      expect(config.commands.single.original, 'custom test');
      expect(mock.reads, 0);
      expect(mock.argLine, isEmpty);
    });

    test(
      'logs CWD warning when pubspec.yaml is missing with null projectRoot',
      () {
        final config = Configuration(mock, false);

        config.inferCommandsIfEmpty();

        expect(config.commands, isEmpty);
        expect(
          mock.argLine,
          contains(
            'Failed to detect test commands: no "pubspec.yaml" found in the current working directory!',
          ),
        );
      },
    );

    test('logs CWD warning when projectRoot is "."', () {
      final config = Configuration(mock, false, projectRoot: '.');

      config.inferCommandsIfEmpty();

      expect(config.commands, isEmpty);
      expect(
        mock.argLine,
        contains(
          'Failed to detect test commands: no "pubspec.yaml" found in the current working directory!',
        ),
      );
    });

    test(
      'normalizes trailing slash on projectRoot when pubspec is missing',
      () {
        final config = Configuration(mock, false, projectRoot: 'packages/app/');

        config.inferCommandsIfEmpty();

        expect(config.commands, isEmpty);
        expect(
          mock.argLine,
          contains(
            'Failed to detect test commands: no "packages/app/pubspec.yaml" found in the project root!',
          ),
        );
      },
    );

    test('infers dart test with full command metadata and custom timeout', () {
      mock.rvFileContents['pubspec.yaml'] =
          'name: sample\nenvironment:\n  sdk: "^3.5.0"\n';
      final config = Configuration(mock, false)
        ..defaultCommandTimeout = const Duration(seconds: 90);

      config.inferCommandsIfEmpty();

      expect(config.commands, hasLength(1));
      final cmd = config.commands.single;
      expect(cmd.original, 'dart test');
      expect(cmd.command, 'dart');
      expect(cmd.arguments, ['test']);
      expect(cmd.expectedReturnValue, 0);
      expect(cmd.group, 'test');
      expect(cmd.directory, '.');
      expect(cmd.timeout, const Duration(seconds: 90));
    });

    test(
      'infers flutter test when flutter: and sdk: flutter are both present',
      () {
        mock.rvFileContents['packages/ui/pubspec.yaml'] =
            'name: ui\ndependencies:\n  flutter:\n    sdk:\tflutter\n';
        final config = Configuration(mock, false, projectRoot: 'packages/ui/');

        config.inferCommandsIfEmpty();

        expect(config.commands, hasLength(1));
        final cmd = config.commands.single;
        expect(cmd.original, 'flutter test');
        expect(cmd.command, 'flutter');
        expect(cmd.arguments, ['test']);
        expect(cmd.expectedReturnValue, 0);
        expect(cmd.group, 'test');
        expect(cmd.directory, '.');
        expect(cmd.timeout, const Duration(seconds: 600));
      },
    );

    test(
      'falls back to dart test when flutter: appears without sdk: flutter',
      () {
        mock.rvFileContents['pubspec.yaml'] =
            'name: sample\nflutter:\n  uses-material-design: true\n';
        final config = Configuration(mock, false);

        config.inferCommandsIfEmpty();

        expect(config.commands.single.original, 'dart test');
        expect(config.commands.single.command, 'dart');
      },
    );

    test(
      'falls back to dart test when sdk: flutter appears without flutter:',
      () {
        mock.rvFileContents['pubspec.yaml'] = 'name: sample\n# comment: sdk: flutter\nenvironment:\n  sdk: ^3.5.0\n';
        final config = Configuration(mock, false);

        config.inferCommandsIfEmpty();

        expect(config.commands.single.original, 'dart test');
        expect(config.commands.single.command, 'dart');
      },
    );

    test('falls back to dart test on malformed pubspec content', () {
      mock.rvFileContents['pubspec.yaml'] = ':::not valid yaml[[[';
      final config = Configuration(mock, false);

      config.inferCommandsIfEmpty();

      expect(config.commands.single.original, 'dart test');
    });
  });

  group('Configuration.validate and addAstBuiltinRules', () {
    Configuration buildValidBase() {
      final config = Configuration(mock, false);
      config.files.add(TargetFile('lib/a.dart', const []));
      config.mutations.add(Mutation(0, '=='));
      config.commands.add(Command('dart test', 'dart', ['test']));
      return config;
    }

    test('throws MutationError when files is empty', () {
      final config = buildValidBase()..files.clear();

      expect(
        config.validate,
        throwsA(
          isA<MutationError>().having(
            (e) => e.toString(),
            'message',
            contains('files: 0 mutation rules: 1 verification commands: 1'),
          ),
        ),
      );
    });

    test(
      'throws MutationError when both mutations and astMutations are empty',
      () {
        final config = buildValidBase()..mutations.clear();

        expect(
          config.validate,
          throwsA(
            isA<MutationError>().having(
              (e) => e.toString(),
              'message',
              contains('files: 1 mutation rules: 0 verification commands: 1'),
            ),
          ),
        );
      },
    );

    test('throws MutationError when commands is empty', () {
      final config = buildValidBase()..commands.clear();

      expect(
        config.validate,
        throwsA(
          isA<MutationError>().having(
            (e) => e.toString(),
            'message',
            contains('files: 1 mutation rules: 1 verification commands: 0'),
          ),
        ),
      );
    });

    test(
      'passes when astMutations are populated and sanitizes default ratings',
      () {
        final config = buildValidBase()..mutations.clear();
        final disabledId = astRuleDefinitions.first.id;
        config.disabledAstRules.add(disabledId);
        config.addAstBuiltinRules();

        expect(config.astMutations, isNotEmpty);
        expect(config.astMutations.any((m) => m.id == disabledId), isFalse);

        config.validate();

        expect(config.ratings.initialized, isFalse);
        expect(config.ratings.failure, 80.0);
        expect(config.ratings.rating(85.0), 'B');
        expect(config.ratings.rating(15.0), 'F');
      },
    );

    test('preserves explicitly configured ratings during validate', () {
      final config = buildValidBase();
      config.ratings.failure = 92.5;
      config.ratings.addRating(95.0, 'S');

      config.validate();

      expect(config.ratings.failure, 92.5);
      expect(config.ratings.rating(96.0), 'S');
    });
  });

  group('Configuration.fromFile and excluded source pruning', () {
    test(
      'loads XML via system.readFile and prunes excluded files/directories',
      () {
        mock.rvFileContents['lib/keep.dart'] = 'int a = 1;';
        mock.rvFileContents['lib/drop.dart'] = 'int b = 2;';
        mock.rvFileContents['lib/gen/auto.dart'] = 'int c = 3;';
        mock.rvFileContents['mutation.xml'] = '''
<mutations version="1.2">
  <files>
    <file>lib/keep.dart</file>
    <file>lib/drop.dart</file>
    <file>lib/gen/auto.dart</file>
  </files>
  <exclude>
    <file>lib/drop.dart</file>
    <directory>lib/gen</directory>
  </exclude>
  <commands>
    <command>dart test</command>
  </commands>
</mutations>
''';

        final config = Configuration.fromFile('mutation.xml', mock, false);

        expect(config.topLevelFound, isTrue);
        expect(config.files.map((f) => f.path).toList(), ['lib/keep.dart']);
        expect(config.commands.single.original, 'dart test');
      },
    );
  });
}
