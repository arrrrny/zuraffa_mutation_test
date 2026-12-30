part of '../mutant_cache.dart';

/// One completed mutant in the checkpoint journal.
class ResumeEntry {
  ResumeEntry({
    required this.id,
    required this.file,
    required this.fileHash,
    required this.environment,
    required this.verdict,
  });

  /// Restores an entry from a decoded NDJSON line, or null if the line is not
  /// a complete entry (a crash can leave a partial last line).
  static ResumeEntry? tryParse(String line) {
    try {
      final decoded = jsonDecode(line);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      final id = decoded['id'];
      final file = decoded['file'];
      final fileHash = decoded['fileHash'];
      final environment = decoded['environment'];
      final verdict = decoded['verdict'];
      if (id is! String ||
          file is! String ||
          fileHash is! String ||
          environment is! String ||
          verdict is! Map<String, dynamic>) {
        return null;
      }
      return ResumeEntry(
        id: id,
        file: file,
        fileHash: fileHash,
        environment: environment,
        verdict: MutantVerdict.fromJson(verdict),
      );
    } catch (_) {
      return null;
    }
  }

  final String id;
  final String file;
  final String fileHash;
  final String environment;
  final MutantVerdict verdict;

  Map<String, dynamic> toJson() => {
    'id': id,
    'file': file,
    'fileHash': fileHash,
    'environment': environment,
    'verdict': verdict.toJson(),
  };
}

/// The append only NDJSON checkpoint journal of a sweep.
///
/// Every completed mutant is written and flushed immediately, so an
/// interrupted run loses at most the mutant that was in flight.
class ResumeJournal {
  ResumeJournal._(this.path, this._handle);

  /// Opens (or creates) the journal at [path] for appending.
  factory ResumeJournal.open(String path) {
    final file = File(path);
    file.parent.createSync(recursive: true);
    return ResumeJournal._(path, file.openSync(mode: FileMode.append));
  }

  /// Reads the completed mutants of a journal.
  ///
  /// Blank lines, partial trailing lines and malformed records are ignored;
  /// the last record of an id wins.
  static Map<String, ResumeEntry> readEntries(String path) {
    final entries = <String, ResumeEntry>{};
    final file = File(path);
    if (!file.existsSync()) {
      return entries;
    }
    for (final line in file.readAsLinesSync()) {
      if (line.trim().isEmpty) {
        continue;
      }
      final entry = ResumeEntry.tryParse(line);
      if (entry != null) {
        entries[entry.id] = entry;
      }
    }
    return entries;
  }

  /// The journal file.
  final String path;

  final RandomAccessFile _handle;

  /// The number of mutants skipped because the journal had them.
  int skipped = 0;

  /// Appends one completed mutant and flushes it to disk.
  void append(ResumeEntry entry) {
    _handle.writeStringSync('${jsonEncode(entry.toJson())}\n');
    _handle.flushSync();
  }

  /// Closes the journal file.
  void close() {
    _handle.closeSync();
  }
}

/// The outcome of a cache or journal lookup.
class MutantReplay {
  MutantReplay(this.verdict, {required this.fromResume});

  final MutantVerdict verdict;

  /// Whether the verdict came from the checkpoint journal (already replayed
  /// once) instead of the cache.
  final bool fromResume;
}

/// Ties the cache and the checkpoint journal to one configuration.
class MutantSession {
  MutantSession({
    this.cache,
    this.journal,
    Map<String, ResumeEntry> resumed = const {},
    required this.environment,
    this.environmentFor,
  }) : resumed = Map.of(resumed);

  final MutationCache? cache;
  final ResumeJournal? journal;
  final Map<String, ResumeEntry> resumed;

  /// The environment of the whole run - the fallback for every file.
  final CacheEnvironment environment;

  /// Resolves the environment of a mutated file, so edits to files outside
  /// its proven closure keep the cached verdicts. Null = [environment] for
  /// every file.
  final CacheEnvironment Function(String file)? environmentFor;

  CacheEnvironment _environmentFor(String file) =>
      environmentFor?.call(file) ?? environment;

  /// Looks up the verdict of [mutant] in [file].
  ///
  /// A journal entry is only replayed when the source file and the
  /// environment are unchanged; a cache entry is keyed by the environment
  /// already.
  MutantReplay? lookup({
    required String file,
    required String sourceHash,
    required MutatedCode mutant,
  }) {
    final environment = _environmentFor(file);
    final entry = resumed[mutantId(file: file, mutant: mutant)];
    if (entry != null &&
        entry.fileHash == sourceHash &&
        entry.environment == environment.digest) {
      journal?.skipped = (journal?.skipped ?? 0) + 1;
      return MutantReplay(entry.verdict, fromResume: true);
    }
    final cached = cache?.lookup(
      mutantCacheKey(file: file, mutant: mutant, environment: environment),
    );
    if (cached != null) {
      return MutantReplay(cached, fromResume: false);
    }
    return null;
  }

  /// Records the [verdict] of a completed mutant in the journal and the
  /// cache; a [TestResult.Timeout] verdict is journaled but not cached
  /// (transient, host-load sensitive).
  void record({
    required String file,
    required String sourceHash,
    required MutatedCode mutant,
    required MutantVerdict verdict,
  }) {
    final environment = _environmentFor(file);
    journal?.append(
      ResumeEntry(
        id: mutantId(file: file, mutant: mutant),
        file: file,
        fileHash: sourceHash,
        environment: environment.digest,
        verdict: verdict,
      ),
    );
    // A transient Timeout is host-load sensitive: caching it would poison
    // the persistent cache until manually deleted, while the journal keeps
    // it for a single resumed sweep.
    if (verdict.result != TestResult.Timeout) {
      cache?.store(
        mutantCacheKey(file: file, mutant: mutant, environment: environment),
        verdict,
      );
    }
  }
}
