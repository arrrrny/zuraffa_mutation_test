# Bug Assessment: Mutant cache digest crashes on binary files under lib/ or test/

- **Slug**: mutant-cache-binary-digest
- **Created**: 2026-12-23
- **Source**: https://github.com/arrrrny/zuraffa_mutation_test/issues/64
- **Verdict**: valid
- **Severity**: high

## Report (verbatim or summarized)

`--cache=<dir>` crashes before any mutant runs when the project has a binary
file under `lib/` or `test/`:

```
Error while processing:
  FileSystemException: Failed to decode data using encoding 'utf-8', path = 'test/src/components/goldens/accordion.png'
#2  SystemInteractions.readFile (package:zuraffa_mutation_test/src/core/system_interactions.dart:107:23)
#3  _rootsDigest (package:zuraffa_mutation_test/src/core/mutant_cache.dart:166:39)
#4  createCacheEnvironment (package:zuraffa_mutation_test/src/core/mutant_cache.dart:251:12)
```

Expected: the digest hashes file bytes, so binary assets contribute to the
digest instead of crashing it. Workaround downstream: drop `--cache`.

## Symptom

With `--cache` enabled, building the cache environment aborts the whole run
(exit 2) as soon as any file below a dependency/test root is not valid UTF-8
(golden PNGs, fonts, archives, fixture binaries). Text files are hashed fine;
binary ones throw `FileSystemException` from `readAsStringSync`.

## Reproduction

1. Create a project tree with `lib/a.dart` (text) and
   `test/src/components/goldens/accordion.png` (PNG bytes).
2. Call `createCacheEnvironment(system: SystemInteractions(false, false),
   configuration: Configuration(system, false),
   dependencyRoots: ['<tmp>/lib'], testRoots: ['<tmp>/test'])`.
3. Observed: `FileSystemException: Failed to decode data using encoding
   'utf-8'` at `system_interactions.dart:107` → `mutant_cache.dart:166`
   (`_rootsDigest`) → `mutant_cache.dart:251` (`createCacheEnvironment`).
   The same crash hits `scopedFilesDigest` (`mutant_cache.dart:124`) and
   `_filesDigest` (`:215`), because they all content-hash through
   `system.readFile`.

Recorded as a red test in `test/core/mutant_cache_test.dart`
(`group('binary files')`, three cases) before the fix.

## Suspected Code Paths

- `lib/src/core/mutant_cache.dart:166` (`_rootsDigest`) — hashes every file
  below the dependency/test roots with `sha256Hex(system.readFile(file))`.
- `lib/src/core/mutant_cache.dart:124` (`scopedFilesDigest`) — same shape for
  per-file scopes; non-Dart files (goldens) are explicitly included by
  `nonDartFiles`.
- `lib/src/core/mutant_cache.dart:215` (`_filesDigest`) and `:246` (coverage
  input) — same text-only read.
- `lib/src/core/system_interactions.dart:106` (`readFile`) —
  `File(path).readAsStringSync()`, strict UTF-8 decode, no byte option.

## Root Cause Hypothesis

High confidence. The digest is a content hash and must treat inputs as opaque
bytes, but it goes through the text reader intended for Dart sources and
configuration files. `readAsStringSync` throws on the first byte sequence that
is not valid UTF-8, so one golden image aborts the sweep before any mutant
runs. Nothing about the digest needs decoded text.

## Proposed Remediation

**Preferred**: add `SystemInteractions.readFileBytes` (`readAsBytesSync`) and
a `sha256Bytes` helper, and use them at every content-hash site in
`mutant_cache.dart`. For valid UTF-8 files the bytes are identical to
`utf8.encode(readFile(...))`, so existing cache keys stay stable; binary files
now contribute their real content instead of crashing. Keep `readFile` as-is
for the text consumers (Dart sources, pubspec, lcov, JSON).

**Alternatives**:
- Hash with `readAsStringSync(allowMalformed: true)` — no crash, but distinct
  binaries can collapse to the same replacement-character text, so digest
  changes could go unnoticed (stale cache hits). Rejected.
- Catch the exception and hash the path only — a changed golden would not
  invalidate the cache. Rejected.

**Files likely to change**:
- `lib/src/core/system_interactions.dart`
- `lib/src/core/mutant_cache.dart`
- `test/core/mock_system_interactions.dart`
- `test/core/mutant_cache_test.dart`
- `test/core/system_interactions_test.dart`

**Tests to add or update**:
- Tree digest over a real temp tree with a binary golden: does not throw, and
  changing one byte of the golden changes the digest.
- `scopedFilesDigest` over the same binary file: same two assertions.
- `readFileBytes` returns the exact bytes of a binary file.

## Risks & Considerations

- Digest stability: unchanged for valid UTF-8 input (byte equality); only
  previously-crashing inputs get new values.
- `MockSystemInteractions` gains a `rvFileBytes` map; `readFileBytes` falls
  back to UTF-8 encoded `rvFileContents` so existing fixtures keep working.
- Scope: only the cache digest changes; other `readFile` consumers are text
  by contract and are untouched.

## Open Questions

- None.
