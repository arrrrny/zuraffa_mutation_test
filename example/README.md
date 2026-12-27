# zuraffa_mutation_test Example

Pub.dev-compliant, offline, self-verifying runnable example for
`zuraffa_mutation_test` (`2.0.7`). It exercises **20 / 20** primary symbols on
both public barrels (`zuraffa_mutation_test.dart` and `mutation_test.dart`),
plus `parseConcurrency` and both CLI executables (`mutation_test` and
`zuraffa_mutation_test`), while preserving the legacy fixture files in this
directory.

## Setup & Run

```bash
cd example

# 1. Resolve local path dependencies
dart pub get

# 2. Format & static analysis
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos

# 3. Run the self-verifying example (exits 0 with "ALL CHECKS PASSED")
dart run bin/zuraffa_mutation_test_example.dart
```

No external network access, credentials, or mutations to repository files are
performed. All live mutation runs execute inside an isolated temporary Dart
package created with `Directory.systemTemp.createTempSync('zmt_example_')` and
removed in `finally`.

The CLI verification checks compile each entrypoint to a temporary kernel
snapshot (`--snapshot=...`) once inside the temp directory so repeated
subprocess checks run deterministically and fast without mutating the repo.

## Feature × Public Surface × Assertion Matrix

| ID | Feature Area | Public Surface | Core Assertions | Status |
| -- | ------------ | -------------- | --------------- | ------ |
| REQ-01 | Version, License & Dual-Barrel Parity | `mutationTestVersion`, `createLicenseText`, `parseConcurrency` | Version matches `../pubspec.yaml` (`2.0.7`) across both barrels; license contains BSD-3-Clause terms; `parseConcurrency` handles `null`/`1`/`4`/`auto`/invalid | PASS |
| REQ-02 | Built-in XML Configurations & Rules | `builtinThresholds`, `builtinMutationRules`, `fullXMLFile`, `dartExcludeStringsConfiguration`, `dartDefaultConfiguration` | All five helpers return non-empty, well-formed XML parsed by `package:xml` with expected `<threshold>`, A–F `<rating>`, `<rules>`, `<exclude>`, and top-level sections | PASS |
| REQ-03 | Core Enums & Report Formats | `MutationEngine`, `TestSelection`, `UntestedPolicy`, `ReportFormat` | All enum variants present (`regex`/`ast`, `none`/`imports`, `fullSuite`/`skip`, all 8 `ReportFormat` values) | PASS |
| REQ-04 | AST Rule Catalog & Dart Validation | `AstRuleIds`, `AstRuleDefinition`, `astRuleDefinitions`, `validateDartSource` | Unique `builtin.ast.*` IDs matching `AstRuleIds`; accepts valid Dart 3 syntax; rejects malformed and corrupt-token input with filename diagnostic | PASS |
| REQ-05 | AST Mutation Generation & Pattern Matching | `AstMatch`, `AstReplacement`, `AstPattern`, `createAstMutations` | Zero mutations in imports, doc comments, annotations, string literals, or regex literals; executable operators mutated; interpolated strings skipped safely; disabling a rule removes it cleanly | PASS |
| REQ-06 | Programmatic `MutationTest` Dry Census & Rules | `MutationTest` | Dry census under `regex`, `ast`, `excludeStrings`, custom XML rules (`builtinRules: false`), custom + builtin XML, `changedSince: 'HEAD'` no-op, and local unguarded refusal | PASS |
| REQ-07 | Programmatic `MutationTest` Live Sweep & Formats | `MutationTest`, `ReportFormat` | Strong suite returns `true`, weak suite returns `false` with survivors, source restored byte-identically, `ReportFormat.ALL` emits all 6 report files, repeated `deterministic: true` JSON runs are byte-identical | PASS |
| REQ-08 | Selection, Policies, Per-Test Coverage & LCOV | `MutationTest`, `TestSelection`, `UntestedPolicy` | `TestSelection.imports` + `UntestedPolicy.skip` reports all mutants not-covered with zero mutant test executions; `fullSuite` + `alwaysRunTests` runs configured test; LCOV `DA:8,0` skips uncovered line while executing `DA:6,1`; `writePerTestCoverage` / `perTestCoverage` fallback keeps kill counts identical | WORKAROUND(#90) |
| REQ-09 | Caching, Resume Journal, Bail, Parallel & Sandbox | `MutationTest` | Content-addressed cache write & `cacheReadOnly` replay with zero writes; unrelated edit keeps scoped cache hits intact; resume journal skips completed mutants; `maxSurvivors: 1` bails after 1 survivor; `concurrency: 2` + `sandbox: true` and `schemata: true` keep working tree untouched | PASS |
| REQ-10 | Compatibility Shim Barrel Smoke Test | `package:zuraffa_mutation_test/mutation_test.dart` (`example/bin/compat_barrel_check.dart`) | Imports solely `mutation_test.dart` (never `zuraffa_mutation_test.dart`) and verifies full runtime parity across all 20 primary symbols + `parseConcurrency` | PASS |
| REQ-11 | `mutation_test` CLI Subprocess | `bin/mutation_test.dart` | Exercises `--version`, `--about`, `--help`, `-s`, `-g`, `--dry --engine=ast`, local refusal (exit `2`), `--changed-since HEAD` (exit `0`), `--allow-local-full --shard 1/2` & `2/2` deterministic JSON, weak suite (exit `1`), invalid `--concurrency`/`--shard`/`--max-survivors` (exit `2`), and legacy `example/config.xml` dry parse | WORKAROUND(#91, #92) |
| REQ-12 | `zuraffa_mutation_test` CLI Subprocess & Parity | `bin/zuraffa_mutation_test.dart` | Byte-identical stdout/stderr for `--version` and `-s`, matching exit codes and stderr routing across `--help`, `--dry`, local refusal, passing/weak sweeps, and `-r` / `-b` / `--always-run-tests` / `--` forwarding | PASS |

## Known Gaps & Workarounds

- **[arrrrny/zuraffa_mutation_test#90](https://github.com/arrrrny/zuraffa_mutation_test/issues/90)** (`REQ-08`): Baseline `MutationTest.checkTests()` passes the literal `{tests}` placeholder to commands instead of expanding test roots when `targetFile == null && testTargets == null`. Isolated workaround in temp fixture runner (`tool/run_tests.dart`) skips literal `{tests}` during baseline checks while still asserting zero mutant test runs under `UntestedPolicy.skip`. Tracked in [`.workarounds/baseline-tests-placeholder/workaround.md`](../.workarounds/baseline-tests-placeholder/workaround.md).
- **[arrrrny/zuraffa_mutation_test#91](https://github.com/arrrrny/zuraffa_mutation_test/issues/91)** (`REQ-11`): CLI `--dry` exits `1` whenever planned mutation count > 0 because dry mutants record `TestResult.Undetected`. Isolated workaround in `example/bin/zuraffa_mutation_test_example.dart` accepts exit `0` or `1` when stdout confirms planned mutations > 0 and source bytes stay untouched. Tracked in [`.workarounds/dry-exit-code/workaround.md`](../.workarounds/dry-exit-code/workaround.md).
- **[arrrrny/zuraffa_mutation_test#92](https://github.com/arrrrny/zuraffa_mutation_test/issues/92)** (`REQ-11`): Invalid `--concurrency` writes its error message to `stdout` via `print()` instead of `stderr` via `handleCommandLineError()`. Isolated workaround checks `stdout` for `--concurrency 0` while keeping strict `stderr` assertions for `--shard` and `--max-survivors`. Tracked in [`.workarounds/concurrency-error-stdout/workaround.md`](../.workarounds/concurrency-error-stdout/workaround.md).

## Legacy Fixture Files

The existing fixture files (`source.dart`, `source2.dart`, `source3.dart`,
`data/source4.dart`, `config.xml`..`config5.xml`, `rules.xml`,
`should_timeout.xml`, `lcov.info`) remain untouched for repository docs and
tests. Running them locally under v2.0.7 requires `--changed-since <ref>`,
`--allow-local-full`, or `--dry`:

```bash
# Read-only census over example/config.xml (note issue #91 exit code)
dart run bin/mutation_test.dart --dry -f none example/config.xml

# Full local sweep (explicit opt-in; writes reports to doc/output)
dart run bin/mutation_test.dart --allow-local-full example/config.xml -o doc/output -f all

# Self-mutation config (example/config2.xml; takes ~30 min)
dart run bin/mutation_test.dart --allow-local-full example/config2.xml
```
