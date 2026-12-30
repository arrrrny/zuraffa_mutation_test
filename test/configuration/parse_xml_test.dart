// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/configuration/builtin_rules.dart';
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/ast_mutation.dart';
import 'package:zuraffa_mutation_test/src/core/errors.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:test/test.dart';

import '../core/mock_system_interactions.dart';

void main() {
  final mock = MockSystemInteractions();
  test('Parse builtin rules', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString(builtinMutationRules());
    expect(configuration.exclusions.length, 14);
    expect(configuration.mutations.length, 32);
    expect(configuration.files.length, 0);
    expect(configuration.commands.length, 0);
  });

  test('engine mode defaults to regex', () {
    final configuration = Configuration(mock, true);
    expect(configuration.engine, MutationEngine.regex);
  });

  test('engine mode ast is parsed', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString(_astEngine);
    expect(configuration.engine, MutationEngine.ast);
  });

  test('engine mode can be switched back to regex', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString(_astEngine);
    configuration.parseXMLString(_regexEngine);
    expect(configuration.engine, MutationEngine.regex);
  });

  test('a command without a timeout gets the default command timeout', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString('''
<mutations version="1.2">
  <files><file>example/source.dart</file></files>
  <commands>
    <command group="test">dart test</command>
  </commands>
  <rules>
    <literal text="one"><mutation text="uno"/></literal>
  </rules>
</mutations>''');
    // Before the fix this stayed null and the engine waited forever for a
    // hung test (issue #105).
    expect(configuration.commands.single.timeout, const Duration(seconds: 600));
  });

  test('default-timeout-seconds overrides the default for commands without a '
      'timeout, while an explicit timeout wins', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString('''
<mutations version="1.2" default-timeout-seconds="7">
  <files><file>example/source.dart</file></files>
  <commands>
    <command group="test">dart test</command>
    <command group="test" timeout="11">dart test extra</command>
  </commands>
  <rules>
    <literal text="one"><mutation text="uno"/></literal>
  </rules>
</mutations>''');
    expect(configuration.commands[0].timeout, const Duration(seconds: 7));
    expect(configuration.commands[1].timeout, const Duration(seconds: 11));
  });

  test('unsupported engine mode is rejected', () {
    final configuration = Configuration(mock, true);
    expect(() {
      configuration.parseXMLString(_invalidEngine);
    }, throwsA(isA<MutationError>()));
  });

  test('ast rules can be disabled individually', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString(_astEngineWithDisabledRule);
    configuration.addAstBuiltinRules();
    final ids = configuration.astMutations.map((mutation) => mutation.id);
    expect(ids, isNot(contains('builtin.ast.arith.add')));
    expect(ids, contains('builtin.ast.arith.sub'));
  });

  test('unknown ast rule id is rejected', () {
    final configuration = Configuration(mock, true);
    expect(() {
      configuration.parseXMLString(_unknownAstRule);
    }, throwsA(isA<MutationError>()));
  });

  test('ast rules are enabled by default', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString(_astEngine);
    configuration.addAstBuiltinRules();
    expect(configuration.astMutations.length, astRuleDefinitions.length);
  });

  test('Parse example string', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString(fullXMLFile());
    expect(configuration.exclusions.length, 14);
    expect(configuration.mutations.length, 32);
    expect(configuration.files.length, 2);
    expect(configuration.commands.length, 2);
    configuration.validate();
  });

  test('Parse file exclusion', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString(_excludeFiles);
    expect(configuration.files.length, 0);
    expect(configuration.excludedPaths.length, 2);
    expect(configuration.excludedPaths[0].isDirectory, false);
    expect(configuration.excludedPaths[0].isFile, true);
    expect(
      configuration.excludedPaths[0].patternParts[0],
      'some/file/to/exclude',
    );
    expect(configuration.excludedPaths[1].isDirectory, false);
    expect(configuration.excludedPaths[1].isFile, true);
    expect(
      configuration.excludedPaths[1].patternParts[0],
      'test/configuration/parse_xml_test.dart',
    );
  });

  test('Parse dir exclusion', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString(_excludeDirectory);
    expect(configuration.files.length, 0);
    expect(configuration.excludedPaths.length, 2);
    expect(configuration.excludedPaths[0].isDirectory, true);
    expect(configuration.excludedPaths[0].isFile, false);
    expect(configuration.excludedPaths[0].patternParts[0], 'lib/');
    expect(configuration.excludedPaths[0].patternParts[1], '**');
    expect(configuration.excludedPaths[0].patternParts[2], '/configuration');
    expect(configuration.excludedPaths[1].isDirectory, true);
    expect(configuration.excludedPaths[1].isFile, false);
    expect(
      configuration.excludedPaths[1].patternParts[0],
      'test/configuration/',
    );
    expect(configuration.excludedPaths[1].patternParts[1], '*');
    expect(configuration.excludedPaths[1].patternParts[2], '.dart');
  });

  test('Input error - wrong version', () {
    final configuration = Configuration(mock, true);
    expect(() {
      configuration.parseXMLString(_wrongVersion);
    }, throwsException);
  });

  test('Input error - lines', () {
    final configuration = Configuration(mock, true);
    expect(() {
      configuration.parseXMLString(_noLineAttributes);
    }, throwsException);
  });

  test('Input error - token', () {
    final configuration = Configuration(mock, true);
    expect(() {
      configuration.parseXMLString(_noTokenAttributes);
    }, throwsException);
  });

  test('Input error - regex', () {
    final configuration = Configuration(mock, true);
    expect(() {
      configuration.parseXMLString(_noRegexAttributes);
    }, throwsException);
  });

  test('Input error - literal', () {
    final configuration = Configuration(mock, true);
    expect(() {
      configuration.parseXMLString(_noLiteralAttributes);
    }, throwsException);
  });

  test('Input error - mutation', () {
    final configuration = Configuration(mock, true);
    expect(() {
      configuration.parseXMLString(_noMutationAttributes);
    }, throwsException);
  });

  test('Input error - no replacement rule', () {
    final configuration = Configuration(mock, true);
    expect(() {
      configuration.parseXMLString(_noMutationChild);
    }, throwsException);
  });

  test('Read from file', () {
    final configuration = Configuration.fromFile(
      './example/should_timeout.xml',
      mock,
      true,
    );
    expect(configuration.exclusions.length, 0);
    expect(configuration.mutations.length, 0);
    expect(configuration.files.length, 1);
    expect(configuration.commands.length, 1);
    expect(() {
      configuration.validate();
    }, throwsException);
  });

  test('Read from file - wildcard1', () {
    final configuration = Configuration.fromFile(
      './example/config5.xml',
      mock,
      true,
    );
    expect(configuration.files.length, 3);
  });

  test('Read from file - wildcard2', () {
    final configuration = Configuration.fromFile(
      './example/config4.xml',
      mock,
      true,
    );
    expect(configuration.files.length, 6);
  });

  test('Dart default rules', () {
    final xml = dartDefaultConfiguration();
    expect(
      xml,
      '<?xml version="1.0" encoding="UTF-8"?>\n'
      '<!-- default-timeout-seconds: root default for the per-command timeout, in seconds; defaults to 600 when omitted. -->\n'
      '<mutations version="1.2">\n'
      '  <directories>\n'
      '    <directory recursive="true">lib\n'
      '      <matching pattern="\\.dart\$"/>\n'
      '    </directory>\n'
      '  </directories>\n'
      '</mutations>\n'
      '',
    );
  });

  test('Parse command select-tests attribute', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString(_commandWithSelectTests);
    expect(configuration.commands.length, 1);
    expect(configuration.commands[0].selectTests, TestSelection.imports);
  });

  test('Input error - unknown select-tests value', () {
    final configuration = Configuration(mock, true);
    expect(() {
      configuration.parseXMLString(_commandWithUnknownSelectTests);
    }, throwsException);
  });

  test('invalid inputs - no version', () {
    final configuration = Configuration(mock, true);
    expect(() {
      configuration.parseXMLString(_noVersion);
    }, throwsException);
  });

  test('invalid inputs - no root', () {
    final configuration = Configuration(mock, true);
    expect(() {
      configuration.parseXMLString(_noRoot);
    }, throwsException);
  });

  test('Parse command early termination attributes', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString(_earlyTerminationCommands);
    expect(configuration.commands.length, 4);
    expect(configuration.commands[0].failFast, true);
    expect(configuration.commands[0].reporter, 'json');
    expect(configuration.commands[0].retry, 1);
    expect(configuration.commands[1].failFast, false);
    expect(configuration.commands[1].reporter, isNull);
    expect(configuration.commands[1].retry, 0);
    expect(configuration.commands[2].failFast, isNull);
    expect(configuration.commands[2].reporter, isNull);
    expect(configuration.commands[2].retry, 0);
    expect(configuration.commands[3].reporter, 'expanded');
  });

  test('Input error - invalid fail-fast attribute', () {
    final configuration = Configuration(mock, true);
    expect(() {
      configuration.parseXMLString(_invalidFailFast);
    }, throwsException);
  });

  test('Input error - empty reporter attribute', () {
    final configuration = Configuration(mock, true);
    expect(() {
      configuration.parseXMLString(_emptyReporter);
    }, throwsException);
  });

  test('Input error - invalid retry attribute', () {
    final configuration = Configuration(mock, true);
    expect(() {
      configuration.parseXMLString(_invalidRetry);
    }, throwsException);
  });

}

String _earlyTerminationCommands = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2">
  <commands>
    <command fail-fast="true" reporter=" json " retry="1">dart test</command>
    <command fail-fast="false">dart test</command>
    <command>dart test</command>
    <command reporter="expanded">dart test</command>
  </commands>
</mutations>
''';

String _invalidFailFast = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2">
  <commands>
    <command fail-fast="maybe">dart test</command>
  </commands>
</mutations>
''';

String _emptyReporter = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2">
  <commands>
    <command reporter="  ">dart test</command>
  </commands>
</mutations>
''';

String _invalidRetry = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2">
  <commands>
    <command retry="-1">dart test</command>
  </commands>
</mutations>
''';

String _wrongVersion = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="0.0">
</mutations>
''';

String _noVersion = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations>
</mutations>
''';

String _noRoot = '''
<?xml version="1.0" encoding="UTF-8"?>
<exclude>
  <lines/>
</exclude>
''';

String _noLineAttributes = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <exclude>
    <lines/>
  </exclude>
</mutations>
''';

String _noTokenAttributes = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <exclude>
    <token begin="//"/>
  </exclude>
</mutations>
''';

String _noRegexAttributes = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <exclude>
    <regex/>
  </exclude>
</mutations>
''';

String _noLiteralAttributes = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <rules>
    <literal>
      <mutation text="aa"/>
    </literal>
  </rules>
</mutations>
''';

String _noMutationAttributes = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <rules>
    <literal text="aa">
      <mutation/>
    </literal>
  </rules>
</mutations>
''';

String _noMutationChild = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <rules>
    <literal text="aa"/>
  </rules>
</mutations>
''';

String _excludeFiles = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>test/configuration/parse_xml_test.dart</file>
  </files>
  <exclude>
    <file>some/file/to/exclude</file>
    <file>test/configuration/parse_xml_test.dart</file>
  </exclude>
</mutations>
''';

String _commandWithSelectTests = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2">
  <commands>
    <command group="test" select-tests="imports">dart test {tests}</command>
  </commands>
</mutations>
''';

String _commandWithUnknownSelectTests = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2">
  <commands>
    <command select-tests="everything">dart test</command>
  </commands>
</mutations>
''';

String _excludeDirectory = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>lib/src/configuration/configuration.dart</file>
    <file>test/configuration/parse_xml_test.dart</file>
  </files>
  <exclude>
    <directory>lib/**/configuration</directory>
    <directory>test/configuration/*.dart</directory>
  </exclude>
</mutations>
''';

String _astEngine = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2">
  <engine mode="ast"/>
</mutations>
''';

String _regexEngine = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2">
  <engine mode="regex"/>
</mutations>
''';

String _invalidEngine = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2">
  <engine mode="bytecode"/>
</mutations>
''';

String _astEngineWithDisabledRule = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2">
  <engine mode="ast">
    <rule id="builtin.ast.arith.add" enabled="false"/>
  </engine>
</mutations>
''';

String _unknownAstRule = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2">
  <engine mode="ast">
    <rule id="builtin.ast.does_not_exist" enabled="false"/>
  </engine>
</mutations>
''';
