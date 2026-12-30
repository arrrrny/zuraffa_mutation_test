import 'dart:io';
import 'dart:isolate';

import 'package:test/test.dart';

/// Every hand-written `lib/src` source is swept, deferred, or generated-excluded —
/// exactly one of the three, never neither and never both.
///
/// `mutation-scope.xml` lists the swept files (`<files><file>`) and the generated
/// excludes (`<generated_excludes><file>`, e.g. `lib/src/oss_licenses.dart`);
/// `mutation-sweep-backlog.txt` names deferred files as `<path>\t<measured reason>`
/// rows. Without this test the lists drift in the one direction nobody notices: a
/// new `lib/src` file that lands in neither, so the instrument grows an ungraded
/// part and no job says so. The backlog is empty because the scope is fully
/// enumerated (not bootstrapped incrementally), per the issue's "(if incremental)"
/// qualifier; the test still enforces the full three-way partition.
const int mutationBacklogBudget = 0;

void main() {
  group('the mutation scope is a total partition', () {
    late String root;

    setUpAll(() async => root = await _packageRoot());

    test('every lib/src dart is in exactly one of scope, backlog, or generated excludes', () {
      final scopeFile = File('$root/mutation-scope.xml');
      final weightsFile = File('$root/mutation-weights.txt');
      expect(
        scopeFile.existsSync(),
        isTrue,
        reason: 'mutation-scope.xml is missing',
      );
      expect(
        weightsFile.existsSync(),
        isTrue,
        reason: 'mutation-weights.txt is missing',
      );

      final scopeXml = scopeFile.readAsStringSync();
      final scoped = _entries(_block(scopeXml, 'files'));
      final generated = _entries(_block(scopeXml, 'generated_excludes'));
      final backlog = _backlogPaths(File('$root/mutation-sweep-backlog.txt'));

      final sources = _dartSources('lib/src', root: root);
      expect(sources, isNotEmpty, reason: 'no sources found under lib/src');

      final scopedAndBacklog = scoped.where(backlog.contains).toList()..sort();
      expect(
        scopedAndBacklog,
        isEmpty,
        reason:
            'a swept file is never also deferred:\n${scopedAndBacklog.join('\n')}',
      );

      final scopedAndGenerated = scoped.where(generated.contains).toList()
        ..sort();
      expect(
        scopedAndGenerated,
        isEmpty,
        reason:
            'a swept file is never also generated-excluded:\n${scopedAndGenerated.join('\n')}',
      );

      final uncovered =
          sources
              .where(
                (String path) =>
                    !scoped.contains(path) &&
                    !backlog.contains(path) &&
                    !generated.contains(path),
              )
              .toList()
            ..sort();
      expect(
        uncovered,
        isEmpty,
        reason:
            'these sources are neither swept, deferred, nor generated-excluded — '
            'add a clean sweep to mutation-scope.xml, a measured row to '
            'mutation-sweep-backlog.txt, or declare the generated exclusion:\n'
            '${uncovered.join('\n')}',
      );

      // a declared backlog row names a real file and carries a measurement, not an opinion
      final backlogFile = File('$root/mutation-sweep-backlog.txt');
      if (backlogFile.existsSync()) {
        for (final line in backlogFile.readAsLinesSync()) {
          final trimmed = line.trim();
          if (trimmed.isEmpty || line.startsWith('#')) continue;
          expect(
            line,
            matches(RegExp(r'\t.*measured mutants?')),
            reason: 'a backlog row is a measurement, not an opinion: "$line"',
          );
          final path = line.split('\t').first.trim();
          expect(
            File('$root/$path').existsSync(),
            isTrue,
            reason: 'the backlog names a file that does not exist: $path',
          );
        }
      }

      expect(
        backlog.length,
        lessThanOrEqualTo(mutationBacklogBudget),
        reason:
            'the backlog is at ${backlog.length} entries and the budget is '
            '$mutationBacklogBudget — a row was added without a promotion',
      );
    });

    test('the weights table describes exactly the scoped files', () {
      final scoped = _entries(
        _block(File('$root/mutation-scope.xml').readAsStringSync(), 'files'),
      );
      final table = <String>{};
      for (final line in File('$root/mutation-weights.txt').readAsLinesSync()) {
        final trimmed = line.trim();
        if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
        table.add(trimmed.split(RegExp(r'\s+')).first);
      }
      expect(
        table,
        scoped.toSet(),
        reason:
            'a scoped file with no weight row partitions with mass 0, and an '
            'unscoped row weights a file the scope does not sweep',
      );
    });
  });
}

/// The block between `<name>` and `</name>` in [xml], or '' when absent.
/// XML comments are stripped first so a header comment can't contain a tag-like
/// string that would fool the block lookup.
String _block(String xml, String name) {
  final withoutComments = xml.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
  final open = '<$name>';
  final close = '</$name>';
  final start = withoutComments.indexOf(open);
  if (start < 0) return '';
  final from = start + open.length;
  final end = withoutComments.indexOf(close, from);
  return end < 0
      ? withoutComments.substring(from)
      : withoutComments.substring(from, end);
}

/// The `<file>` entries inside an already-extracted block, sorted.
List<String> _entries(String block) {
  final paths = RegExp(r'<file>([^<]*)</file>')
      .allMatches(block)
      .map((RegExpMatch m) => m.group(1)!.trim())
      .toList();
  paths.sort();
  return paths;
}

/// Deferred paths from the backlog (`<path>\t<reason>`, `#` comments and blank
/// lines skipped). A missing backlog means nothing is deferred (not incremental).
List<String> _backlogPaths(File file) {
  if (!file.existsSync()) return const <String>[];
  final paths = file
      .readAsLinesSync()
      .where((String line) => line.trim().isNotEmpty && !line.startsWith('#'))
      .map((String line) => line.split('\t').first.trim())
      .toList();
  paths.sort();
  return paths;
}

/// Every `.dart` source under [relative], repo-relative and sorted.
List<String> _dartSources(String relative, {required String root}) {
  // Normalize the root to forward slashes first: on Windows the file paths from
  // the listing are converted to forward slashes below, so an unnormalized
  // (backslash) root would fail to strip and leave absolute paths in the list.
  final normalizedRoot = root.replaceAll(r'\', '/');
  final paths = Directory('$root/$relative')
      .listSync(recursive: true)
      .whereType<File>()
      .map(
        (File f) =>
            f.path.replaceAll(r'\', '/').replaceFirst('$normalizedRoot/', ''),
      )
      .where((String path) => path.endsWith('.dart'))
      .toList();
  paths.sort();
  return paths;
}

/// The package root, resolved from the package URI rather than the process working
/// directory: `dart test` runs suites concurrently and `Directory.current` is
/// process-wide, which is lethal for a sibling that reads the manifests relatively.
Future<String> _packageRoot() async {
  final resolved = await Isolate.resolvePackageUri(
    Uri.parse('package:zuraffa_mutation_test/mutation_test.dart'),
  );
  return Directory(resolved!.toFilePath()).parent.parent.path;
}
