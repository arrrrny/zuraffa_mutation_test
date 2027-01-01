## 2.0.13

### Added

- Run-level stall detection (#252, fixes arrrrny/zuraffa#2674): a run that goes silent with no living child process is killed and the report names the last mutant instead of hanging forever; worker loops stop on stall so they cannot re-loop.
- Mirrored test suites for 14 previously untested core and reports modules (MT-22, #256).
- Wave-3b mutation-weights census: `mutation-weights.txt` refreshed (3408 mutants / 73 files) and `stall_tracker.dart` added to the mutation scope and weights (#257).

### Fixed

- MT-01: store file-relative match offsets in `MutantDescriptor` (#232).
- MT-02: single-pass `ResolvedAstRuleIndex` shares one collector walk per file (#233).
- MT-03: resolve coverage lookups against `projectRoot` instead of the CWD (#234).
- MT-04: apply `textExclusionsFor` in the non-planned `FileMutationIndex` fallback paths (#235).
- MT-05: skip identical adjacent arguments in the resolved `swapArguments` rule (#236).
- MT-06: traverse adjacent strings in the resolved collector (#237); re-landed in #259 after the #237 merge commit never reached master.
- MT-07: return and cancel `ProcessSignal` subscriptions in `registerAbortHandlers` (#238).
- MT-08: guard zero denominators in `AppProgressBar` `endFile` and ETA math (#239).
- MT-09: enforce keyword word boundaries in the schema statement prefixes (#240).
- MT-10: wrap malformed XML regex patterns in `MutationError` and reject non-positive `<lines>` bounds (#241).
- MT-11: ignore commented-out flutter lines in `pubspec.yaml` when inferring the test command (#242).
- MT-12: emit `_xmlEngine` from `fullXMLFile` so the sample AST resolves; the `-s` sample XML documents the ast-resolved engine (#243).
- MT-14: declare `Future<void> main` and await the CLI in the executable entry point (#245).
- MT-17: preserve escaped backslash pairs in `RegexReplacement` unescaping; collapse full backslash runs before escapes (#248).
- MT-19: per-file `AstRuleIndex` for the ast engine; final `MutationTest` run collaborators (#254).
- MT-24: substitute every adjacent `$N` group token in `RegexReplacement` (#258) and render the md report tests deterministically (#260).

### Changed

- MT-13: reuse one `AstPattern` handle per rule id in the resolved AST collector (#244).
- MT-15: drop the dead `replaceAll('*', '\*')` no-op in `MutatedLine.toMarkdown` (#246).
- MT-16: O(1) visited set in `parseProcessSnapshot` descendant BFS (#247).
- MT-18: break both `lib/src` import cycles (#250).
- MT-20: extract `_sliceAdded()` shared by `toHTML` and `formatMutatedCodeToHTML` (#249).
- MT-21: move 10 pure helpers into `core/text_helpers.dart`, re-exported from `string_helpers` (#251).
## 2.0.12

### Added

- Wave-3 hermetic configuration coverage: 295 mutants across infer/validate and XML parsing (#227).
- Hermetic configuration isolation for the wave-3 tranches (#227).

### Fixed

- Canonicalize the monorepo pubspec lookup in `TestSelectionEngine` (#229, #230).
- POSIX-only guards and Windows-separator `projectRoot` regression coverage for #229.

## 2.0.11

### Added

- Optional type-resolved AST mutation engine (`AnalysisContextCollection`) behind `--engine ast` (#141).
- POSIX process groups (`setsid` / `kill -PGID`) for leak-proof descendant cleanup without `ps` polling (#142).
- Exported the `Shard` and `MutationTest` contract types from the public barrel (#133).
- `--changed-since` with no matching changes resets per-run cursor state and emits an empty report (#168).
- Declared the `local_ci.sh` gate-timeout budget (10800s) so the 5-job gate is not cut at 5400s (#193).

### Fixed

- AST engine: unwrap `AwaitExpression` for void-call removal (#154); skip named-arg spans and identical adjacent args in argument swaps (#155); limit the string-operand guard to arithmetic operators (#153); guard uncompilable `Set` and flow-promotion mutants (#126); align `StringInterpolation` handling and bound the parse cache (#143); explicit `--engine` survives an `<engine mode="...">` XML element (#157).
- Parallel execution: wire mutant cache, resume journal and bail/max-survivors (#112); run the full eligible suite behind per-test killers (#113); forward `scopedFiles` through `createReport` and align the JSON report schema (#130); preserve `killingTestFile`/`killingTestDurationMs` in `MutantVerdict` and on cache/resume replay (#114); record the killing test duration from `testDone`/`testStart` (#158).
- CLI/configuration: fail closed when `--schemata` is combined with `--concurrency > 1` or `--sandbox` (#116); validate XML numerics/thresholds with `MutationError` and `defaultCommandTimeout` for inferred commands (#131); fix `runsDartOrFlutterTests` detection and `_testArguments` handling (#122); propagate `projectRoot` through `ImportGraph`, `TestSelectionEngine`, `Configuration` and `CacheEnvironment` (#123); replace the hand-rolled directive lexer with `package:analyzer` `parseString` (#124); fix directive offsets and nested interpolation quotes in `codeMask` (#125); fix full-interval exclusion overlap in `positionOk`/`_isPositionOk` (#120); close the `TestRunner.kill()` pre-start race and `drainGrace` stream leaks (#128); guard `WorkerWorkspace` copy-on-write self-recursion and dispose resilience (#132); escape HTML/XML report fields and fix CRLF stripping/absolute HTML links (#129).
- Process/cache: async `processTreeRssKb` in `memoryWatch`, drained stderr and bounded Windows `taskkill` (#117); include containment and test-selection options in the `CacheEnvironment` digest and custom-root assets (#118); add the part→library back-edge to `ImportGraph` (#156).
- Windows CI: absolute report paths and POSIX-only scoping (#118, #149, #176, #198).

### Changed

- Extracted the CLI entrypoint from `bin/mutation_test.dart` into `lib/src/cli/` (#140).
- Updated README, CLI `--help` and `-s` XML docs for the 2.0.10 timeout and v2 flags (#135); refreshed `lib/src/oss_licenses.dart` (#144); removed resolved workarounds and tightened example assertions (#134, #194, #197, #204).
- `release.sh` runs `format --fatal-infos`, `release.yml` versions the Windows archive, and the tag/pubspec version is checked (#137).
- CI: cancel PR runs on close and keep a per-PR concurrency group (#209, #218).

## 2.0.10

### Fixed

- `#105` — bound commands that omit a timeout (no more unbounded 0-CPU wait): a command without `timeout` now gets a 600s default (overridable via the root `default-timeout-seconds` attribute) so a hung test process is killed and the sweep continues instead of stalling forever (PR #106).

## 2.0.9

### Fixed

- `#99` — bound the process-table reads in the kill path so a hung process-table read can not freeze the sweep (PR #101); fixes the dws_engine.dart mutation gate stalling at ~0% CPU.

## 2.0.8

### Added

- `#91` — a dry census now exits 0 and reports the planned mutations.
- `#90` — baseline runs expand the `{tests}` placeholder across the selected suite.
- `#86` — `release.sh` fast path: `production --skip` / `SKIP_LOCAL_CHECKS=1`
  skips the release gate and keeps preflight, publish, tag, push-tag and verify.

### Fixed

- `#92` — an invalid `--concurrency` writes its diagnostic to stderr, not
  stdout, so machine-readable output stays clean.
- Split `lib/src/core/schema.dart`, `mutant_cache.dart` and `html_report.dart`
  into cohesive <=600-LOC part files (#71, #74); no behavior change.
- Restored master green after a flaky failure (#84).

## 2.0.7

- `Range` is now a `sealed class` with `TokenRange`/`LineRange`/`RegexRange` as
  `final class` variants, and `FileMutationIndex._buildIntervals` uses an
  exhaustive `switch` instead of an `if`-chain with an `UnsupportedError`
  fallback. Behavior is unchanged for all three variants. **Breaking for any
  external code that extends/implements `Range`** — sealing forbids subtypes
  outside this library; coordinate a major version if you rely on that.
- Mutation self-gate: scope, weights, coverage-floor step and inventory test
  (#67), with `coverage-floor.txt` measured from the full suite.
- Split `configuration.dart` (680 LOC) into cohesive <=600-LOC part files (#73).
- Standardized on `zuraffa_ci ^1.5.7` (#75).

## 2.0.6

- Hash file bytes in the mutant cache digest (#64).

## 2.0.5

- The local scope policy test passes its fixture paths as arguments (#61).

## 2.0.4

- The `dart.yml` CI matrix is green on Windows (#57).

## 2.0.3

- Decomposed the 1,714-LOC runner monolith into cohesive part modules.
- Hardened stream draining, the process snapshot and the Windows RSS guard (#51).
- Routed legacy report deprecation warnings through SystemInteractions.
- CI repairs duplicate `run` keys, packages both binaries and gates `--fatal-infos` (#50).
- Stabilized the load-dependent process tests (#55).

## 2.0.2

- fleet rollout bump for the dev.58 train.

## 2.0.1
 - BREAKING behavior: local full-scope mutation now requires explicit per-invocation consent. Use `--changed-since <ref>` for Git-proven changed-scope automation or `--allow-local-full` for one deliberate maintainer run. Direct API callers use `changedSince:` or `allowLocalFull: true`.
 - Enforced the same scope decision at the real process boundary, including direct runner calls and sandbox workers. GitHub Actions full and sharded runs, help, version, and dry census retain their existing behavior.

## 2.0.0
 - BREAKING: requires Dart 3.13 or newer (the AST engine depends on package:analyzer).
 - BREAKING: the package is renamed. `mutation_test` is now `zuraffa_mutation_test`, a maintained fork of
   domohuhn/mutation-test. Replace `mutation_test:` with `zuraffa_mutation_test:` in your pubspec and
   `package:mutation_test/` with `package:zuraffa_mutation_test/` in your imports. Both executable names are kept,
   `mutation_test` and `zuraffa_mutation_test`, so `dart run mutation_test`, the existing binary,
   the XML configuration format and every report format work unchanged.
 - Added `--per-test-coverage=<json>` / `--write-per-test-coverage=<path>`: a per-test coverage index runs
   every mutant against the test files executing its line, ordered by past kills and duration (fastest
   known killer first under `--fail-fast-tests`); lines without data run the file-level suite
 - The mutant cache (`--cache`) scopes its environment digest per file through the import graph when every
   test command runs with `--select-tests=imports`: editing an unrelated library or test no longer
   invalidates cached verdicts; any doubt falls back to the full-tree digest
 - Added `--fail-fast-tests`: a test command stops at the first failing test and the json events of
   dart/flutter test commands are streamed, so a killed mutant no longer runs the whole suite
 - Added `--select-tests=imports`: static Dart import-graph test selection runs only the test files that
   transitively import the mutated file; `--untested-policy` and `--always-run-tests` decide what happens
   when no test imports a file
 - Added `--schemata` / `--mode=schemata`: all mutants of a file are injected at once and switched at runtime
   through MUTATION_TEST_ACTIVE_ID, saving one compilation per mutant
 - Added `-j`/`--concurrency=<N or auto>` to run mutations in parallel, each on its own worker in an isolated workspace
 - Added `--sandbox` to run every mutation in an isolated copy of the project instead of the working tree
 - Added per-test coverage mapping with adaptive fastest-killer-first test ordering and fixed an off-by-one
   error in FileCoverage.isUncovered
 - Added `--cache=<directory>`, `--cache-read-only` and `--no-cache` for a content-addressed mutant result cache
   and `--resume=<file>` to resume an interrupted run from its checkpoint journal
 - Added `--engine=ast`, a Dart AST-aware mutation engine that skips comments, annotations and string literals
   and never emits uncompilable mutants
 - Added `--shard=<index/total>` to split one mutation run across CI jobs, `-f json` for a structured JSON
   report and `--deterministic` for byte-identical machine-readable reports
 - Fixed process-tree leaks on timeout and abort (kill with escalation), crash-safe restoration of mutated
   files, SIGTERM handling, unbounded stdout/stderr capture and XML command parsing
 - Fixed PathMatcher matching and crashes, ProgressBar totals, MutationIterator aliasing, HTML escaping in
   MutatedLine.toHTML() and the order of file listings
 - Strict analyzer settings (strict-casts, strict-inference, strict-raw-types), clean CLI exit codes,
   stderr diagnostics and immutable API types
 - Performance: precomputed exclusion/whitelist intervals and line-offset tables, a single-pass MutantPlan,
   one LineIndex per file and a non-materializing mutation count for `--dry`
 - Fixed a RangeError in createMutatedLine for zero-width regex matches at a line boundary
 - Added a release flow (PUBLISH.md, scripts/release.sh) that runs CI's clean-checkout gate on a pristine
   clone before anything is published

## 1.8.1
 - Added "part" and "part of" to the default exclusion list
 - The test runner will no longer wait for all eternity if a process has a timeout but ignores SIGKILL
 - Deprecated markdown and XML reports. Please use html and xunit instead. 

## 1.8.0
 - The input files element now accepts the wildcards * and ** in its path
 - Added an option to exclude whole directories in the exclude tag. These options also accept the wildcards * and **.

## 1.7.1
 - Fixed issues when inferring test commands: the working directory will be set to the current directory and on windows the commands are run inside a shell environment

## 1.7.0
 - Added new builtin rules that remove lines of code (void function calls and contents of arrays)
 - Coverage information is provided in the html report: line numbers of instrumented lines are displayed in red and executed lines are displayed in green
 - Fixed a problem when the user provides quality thresholds

## 1.6.0
 - Added the option to exclude lines not covered by tests. You can pass a file with coverage information in the lcov format via
   the command line flag "--coverage".
 - Added the (experimental) option to strings from the mutations via command line switch.
 - Added a mutation that removes break statements from switches

## 1.5.1
 - Fixed a bug that causes the mutation test to stop in case the mutation reduces the code size near the end of the file.

## 1.5.0
 - Optional function arguments are no longer swapped
 - If no test command is given, the program will try to infer it from pubspec.yaml
 - A single invocation of the program will now always produce a single report named mutation-test in the given output directory

## 1.4.0
 - Added junit/xunit style XML reports to conform to the standard for test tools.
   It should now be possible to upload the results in tools like Polarion.
 - Performing a dry run will now generate the specified outputs. All mutations
   defined by the rules will be marked as undetected.
 - Added optional "id" attribute to rules in the xml configuration file
 - xml configuration file version increased to 1.1
 - Added a column in the generated html report that shows the mutation pattern and id
 - Require dart 3

## 1.3.4
 - Improved mutation rules that switch function arguments
 - Updated dependencies

## 1.3.3
 - Improve builtin rules with operators like "+=". There should be less useless mutations that are always detected now.
 - The \<exclude\> element in xml rule definitions now supports the exclusion of files by listing them as \<file\> element.

## 1.3.2
 - Added builtin rules to swap arguments on function calls.
 - Added a dark theme (prefers-color-scheme: dark) for html reports.

## 1.3.1
 - Fixed bugs when creating reports.
 - Added additional unit tests so that the files are listed in coverage metrics

## 1.3.0
 - Files without mutations are now no longer reported as NaN % mutations
 - Detected and mutations with timeouts are reported in the generated html
 - Updated the builtin rules to not test for +-0 and to exclude ++ and --

## 1.2.2
 - Fixed minor problems with the generated html files. Source code strings are escaped and a table was fixed.

## 1.2.1
 - Renamed executable to "mutation_test" follow dart file conventions.
 - Added exclusion rules for dart import and export statements in the default rule set.

## 1.2.0

- Html reports are prettier. The look of the files is inspired by the lcov reports.
- Running the program without any arguments no longer causes an error. Instead, the program
  will assume that you are using a dart project, so alle files in lib/ will be mutated and
  tested via dart test.

## 1.1.2

- Licenses of transitive dependencies are now also shown with argument "--about"

## 1.1.1

- All licenses are automatically collected and displayed via about
- The progress bars for file and total have the same length
- Archives should have correct layout for linux and mac


## 1.1.0

- Fixed bug on release creation
- Multiple rules can be provided via command line
- Input files can be source files and not just xml

## 1.0.0

- Initial version.
