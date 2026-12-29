---
schema_version: 1
repo: arrrrny/zuraffa_mutation_test
layout: cli-dart
primary_package: zuraffa_mutation_test@2.0.10
generated_from_commit: 57ecb29
existing_example_status: non-pubdev
packages:
  - name: zuraffa_mutation_test
    path: .
    kind: cli
    example_dir: example
    entrypoint: example/bin/zuraffa_mutation_test_example.dart
total_requirements: 12
---

# Example Plan — zuraffa_mutation_test

## 1. Package Mission, Ecosystem Role & Repo Rules

- **Mission**: Measure automated test-suite quality by mutating source files (using regex rules or Dart's AST engine) and running configured test commands to verify tests detect each behavioral change. Drop-in maintained fork of `mutation_test` with fail-fast test streaming, static import-graph test selection, per-test coverage ordering, schemata execution, parallel sandboxed workers, content-addressed mutant caching, resumable journals, mutant-level sharding, and deterministic JSON/xUnit/HTML reports.
- **Ecosystem role**: Core mutation-testing execution engine for the Zuraffa v8 ecosystem (`arrrrny/zuraffa*`, `arrrrny/zorphy*`), invoked directly by developers and orchestrated by `zuraffa_mutation_gate` and `zuraffa_ci`. Runtime dependencies: `analyzer` (`^14.8.0`), `args` (`^2.3.0`), `crypto` (`^3.0.0`), `path` (`^1.8.3`), `xml` (`^7.0.0`).
- **Package & barrel inventory**:
  - Package name: `zuraffa_mutation_test` (`2.0.10`, Dart SDK `>=3.13.0 <4.0.0`, publishable)
  - Public barrels (2 — identical surface; `mutation_test.dart` re-exports `zuraffa_mutation_test.dart`):
    - `lib/zuraffa_mutation_test.dart` (`20` primary symbols in scanner inventory; also re-exports `parseConcurrency` from `src/core/concurrency.dart` noted in Section 5)
    - `lib/mutation_test.dart` (compatibility shim re-exporting `package:zuraffa_mutation_test/zuraffa_mutation_test.dart`; `20` primary symbols)
  - CLI executables (`executables:` / `bin/`):
    - `mutation_test` (`bin/mutation_test.dart`)
    - `zuraffa_mutation_test` (`bin/zuraffa_mutation_test.dart`, delegates directly to `bin/mutation_test.dart`)
- **Mandatory repo rules** (from `README.md` and `~/.agents/AGENTS.md`):
  - **Local mutation scope policy (v2.0.1+)**: A local CLI/library mutation run without `--changed-since <ref>` or `--allow-local-full` fails before modifying sources or running tests (`GITHUB_ACTIONS=true` is the sole exempted host environment). Help, version, about, `-s`, `-g`, and `--dry` census stay available locally.
  - **Three-value exit-code contract**: `0` all mutations killed / threshold met, `1` surviving mutant(s) or rating below threshold, `2` usage/configuration/processing error. Diagnostics go to `stderr`; reports/progress go to `stdout`.
  - **Clean static checks**: `dart analyze --fatal-infos`, `dart format --output=none --set-exit-if-changed .`, and `dart test` green.
  - **Preserve existing fixture files**: Existing `example/source*.dart`, `example/data/source4.dart`, `example/config*.xml`, `example/rules.xml`, `example/lcov.info`, and `example/should_timeout.xml` are referenced by repository documentation/tests and must not be deleted or broken when turning `example/` into a pub.dev-compliant package.
  - Spelling rule: GitHub owner is `arrrrny` (exactly four `r`s).

## 2. Current Example Audit & Pub.dev Compliance Gap

An `example/` directory exists today, but it is **non-pubdev**: it holds only 4 sample Dart fixture files (`source.dart`, `source2.dart`, `source3.dart`, `data/source4.dart` — 102 lines total), XML configs (`config.xml`..`config5.xml`, `rules.xml`, `should_timeout.xml`), `lcov.info`, and a short `README.md` referencing a legacy `./mutation_test` invocation — with **no `example/pubspec.yaml`** and **no runnable Dart package example entrypoint** (`0 / 20` primary symbols exercised on either barrel).

| Check | Current State | Required Target | Gap? |
| ----- | ------------- | --------------- | ---- |
| Example directory location | Present at `example/`, fixture-only (no Dart package metadata) | Pub.dev-discoverable runnable Dart package at `example/` (preserving existing fixtures) | Yes |
| `example/pubspec.yaml` | Missing | `publish_to: none` + `path: ../` dependency on `zuraffa_mutation_test` | Yes |
| `example/README.md` | Present (23 lines; legacy `./mutation_test example/config.xml` snippets without `--changed-since` / `--allow-local-full`) | Full feature × surface × assertion table + v2.0.10 offline run commands | Yes |
| Entrypoint (`example/bin/zuraffa_mutation_test_example.dart`) | Missing (only fixture files `source.dart`, `source2.dart`, `source3.dart`, `data/source4.dart`) | Self-verifying runnable demo exiting non-zero on failure | Yes |
| Headless verification test | Not applicable (pure Dart CLI; optional companion `dart test` allowed) | Clean `dart run` verification covering all 12 REQs | Yes |
| Primary API coverage | `0 / 20` on `zuraffa_mutation_test.dart`; `0 / 20` on `mutation_test.dart` | `20 / 20` on BOTH barrels + BOTH CLIs (`mutation_test`, `zuraffa_mutation_test`) | Yes |

### Existing Fixture Inventory (Preserve)

- `example/source.dart`, `example/source2.dart`, `example/source3.dart`, `example/data/source4.dart` (102 lines of sample Dart code)
- `example/config.xml`, `example/config2.xml`, `example/config3.xml`, `example/config4.xml`, `example/config5.xml`, `example/rules.xml`, `example/should_timeout.xml`, `example/lcov.info`
- These remain untouched as fixtures; the new pub.dev-compliant runnable example lives alongside them under `example/pubspec.yaml` and `example/bin/zuraffa_mutation_test_example.dart`.

## 3. Execution & Verification Harness

Exact commands `package-example-build` must run to resolve, format, analyze, and verify the example offline and deterministically:

```bash
cd example
# 1. Resolve local path dependencies
dart pub get

# 2. Format & static analysis
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos

# 3. Run self-verifying example (temp sample Dart package + both barrels + both CLIs)
dart run bin/zuraffa_mutation_test_example.dart
```

- **Exit-code & output contract**: Prints `[PASS] REQ-XX: <title>` for each requirement, `[WORKAROUND arrrrny/zuraffa_mutation_test#N]` or `[BLOCKED arrrrny/zuraffa_mutation_test#N]` if an issue was filed, and ends with `ALL CHECKS PASSED` (exit `0`). Any unexpected assertion failure exits non-zero.
- **Offline determinism strategy**:
  - **Temp sample Dart package**: Create an isolated `Directory.systemTemp.createTempSync(...)` sample package with a tiny `pubspec.yaml` (zero external network deps — uses pure Dart `dart` assert/exit test scripts or pre-copied package config), `lib/calc.dart`, `lib/untested.dart`, `test/calc_test.dart`, and `git init` + initial commit (so `--changed-since` can prove real diffs offline!). Clean up in `finally`.
  - **Never mutate repository files**: Neither `example/source*.dart` nor root `lib/` files are ever mutated by the example; all mutation runs (including `--allow-local-full` inside the isolated temp fixture and `--changed-since HEAD`) target only the temp sample Dart package.
  - **Local-scope policy check**: Explicitly clear `GITHUB_ACTIONS` in a subprocess call to verify that local runs without `--changed-since` or `--allow-local-full` fail closed (exit `2`) before modifying any file in the temp package.

## 4. Exhaustive Requirements Matrix

| ID | Package / Barrel | Feature Area | Public Surface | Core Assertions | Status |
| -- | ---------------- | ------------ | -------------- | --------------- | ------ |
| REQ-01 | `zuraffa_mutation_test` / `zuraffa_mutation_test.dart` & `mutation_test.dart` | Version, License & Dual-Barrel Parity | `mutationTestVersion`, `createLicenseText`, `parseConcurrency` (extra export) | Both barrels expose identical version, license text, and symbols; `parseConcurrency` handles int/`auto`/invalid | PASS |
| REQ-02 | `zuraffa_mutation_test` / `zuraffa_mutation_test.dart` | Built-in XML Configurations & Rules | `builtinThresholds`, `builtinMutationRules`, `fullXMLFile`, `dartExcludeStringsConfiguration`, `dartDefaultConfiguration` | Every helper returns well-formed XML matching `<mutations>` schema with thresholds, rules, and exclusions | PASS |
| REQ-03 | `zuraffa_mutation_test` / `zuraffa_mutation_test.dart` | Core Enums & Report Formats | `MutationEngine`, `TestSelection`, `UntestedPolicy`, `ReportFormat` | Exercises all enum variants (`regex`/`ast`, `none`/`imports`, `fullSuite`/`skip`, all 8 `ReportFormat` values) | PASS |
| REQ-04 | `zuraffa_mutation_test` / `zuraffa_mutation_test.dart` | AST Rule Catalog & Dart Validation | `AstRuleIds`, `AstRuleDefinition`, `astRuleDefinitions`, `validateDartSource` | Every `AstRuleDefinition` has unique `builtin.ast.*` id; `validateDartSource` accepts valid Dart and rejects syntax errors | PASS |
| REQ-05 | `zuraffa_mutation_test` / `zuraffa_mutation_test.dart` | AST Mutation Generation & Pattern Matching | `AstMatch`, `AstReplacement`, `AstPattern`, `createAstMutations` | Mutates executable code only; skips comments, imports, exports, annotations, and string literals | PASS |
| REQ-06 | `zuraffa_mutation_test` / `zuraffa_mutation_test.dart` | Programmatic `MutationTest` Dry Census & Built-in/Custom Rules | `MutationTest` | Runs `--dry` census over temp sample package with both `regex` and `ast` engines without modifying files | PASS |
| REQ-07 | `zuraffa_mutation_test` / `zuraffa_mutation_test.dart` | Programmatic `MutationTest` Live Sweep, All Formats & Determinism | `MutationTest`, `ReportFormat` | Runs killed (exit true) & surviving (exit false) sweeps, generates deterministic JSON/xUnit/JUnit/HTML reports | PASS |
| REQ-08 | `zuraffa_mutation_test` / `zuraffa_mutation_test.dart` | Selection, Policies, Per-Test Coverage & LCOV Filtering | `MutationTest`, `TestSelection`, `UntestedPolicy` | Exercises `TestSelection.imports`, `UntestedPolicy.skip`/`fullSuite`, `alwaysRunTests`, `coverage`, `perTestCoverage`/`writePerTestCoverage` | PASS |
| REQ-09 | `zuraffa_mutation_test` / `zuraffa_mutation_test.dart` | Caching, Resume Journal, Bail, Parallel & Sandbox | `MutationTest` | Verifies cache write/read-only replay, `maxSurvivors` bail, `concurrency`, `sandbox` isolation, and `schemata` option | PASS |
| REQ-10 | `zuraffa_mutation_test` / `mutation_test.dart` | Compatibility Shim Barrel Smoke Test | `mutation_test.dart` (all 20 re-exported symbols) | Imports solely `package:zuraffa_mutation_test/mutation_test.dart` and verifies full runtime parity with primary barrel | PASS |
| REQ-11 | `zuraffa_mutation_test` / `bin/mutation_test.dart` | `mutation_test` CLI Subprocess | `bin/mutation_test.dart` (`mutation_test`) | Tests `--version`, `--about`, `--help`, `-s`, `-g`, `--dry`, `--changed-since`, `--allow-local-full`, `--shard`, `--deterministic`, local refusal | PASS |
| REQ-12 | `zuraffa_mutation_test` / `bin/zuraffa_mutation_test.dart` | `zuraffa_mutation_test` CLI Subprocess & Parity | `bin/zuraffa_mutation_test.dart` (`zuraffa_mutation_test`) | Confirms identical behavior, stdout/stderr routing, and 0/1/2 exit codes vs `mutation_test` against temp package | PASS |

### REQ-01: Version, License & Dual-Barrel Parity

- **Package & Barrel(s)**: `zuraffa_mutation_test` — `package:zuraffa_mutation_test/zuraffa_mutation_test.dart` & `package:zuraffa_mutation_test/mutation_test.dart`
- **Target Example File(s)**: `example/bin/zuraffa_mutation_test_example.dart`
- **Public Surface Covered**: `mutationTestVersion`, `createLicenseText` (plus extra exported helper `parseConcurrency`)
- **Scenario to Implement**: Compare `mutationTestVersion()` and `createLicenseText()` imported from both `zuraffa_mutation_test.dart` and `mutation_test.dart` against `../pubspec.yaml` (`2.0.10`). Exercise `parseConcurrency` across `null`, `'1'`, `'4'`, `'auto'`, `'0'`, `'-2'`, and `'invalid'`.
- **Assertions Required**:
  - `mutationTestVersion()` contains `2.0.10` and matches identically across both barrels.
  - `createLicenseText()` is non-empty and references `BSD-3-Clause`.
  - `parseConcurrency(null) == 1`, `parseConcurrency('4') == 4`, `parseConcurrency('auto') >= 1`, and invalid values (`'0'`, `'-2'`, `'abc'`) return `null`.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Verify `mutationTestVersion()` has not drifted from `pubspec.yaml` (`2.0.10`).
  - Verify `lib/mutation_test.dart` stays a strict re-export of `lib/zuraffa_mutation_test.dart` with zero divergent symbols.

### REQ-02: Built-in XML Configurations & Rules

- **Package & Barrel(s)**: `zuraffa_mutation_test` — `package:zuraffa_mutation_test/zuraffa_mutation_test.dart`
- **Target Example File(s)**: `example/bin/zuraffa_mutation_test_example.dart`
- **Public Surface Covered**: `builtinThresholds`, `builtinMutationRules`, `fullXMLFile`, `dartExcludeStringsConfiguration`, `dartDefaultConfiguration`
- **Scenario to Implement**: Call all five XML template/configuration builders and parse each returned string with `package:xml` (`XmlDocument.parse`) to verify valid well-formed XML containing expected `<mutations>`, `<threshold>`, `<rules>`, and `<exclude>` elements.
- **Assertions Required**:
  - All 5 helpers return non-empty, well-formed XML documents.
  - `builtinThresholds()` defines failure threshold and A–F `<rating>` tiers.
  - `builtinMutationRules()` contains literal and regex mutation rules.
  - `dartExcludeStringsConfiguration()` adds string exclusion rules absent from or stricter than `dartDefaultConfiguration()`.
  - `fullXMLFile()` documents all supported top-level XML blocks.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Probe `fullXMLFile()` and `builtinMutationRules()` to confirm no unescaped XML entities or invalid comments cause parser failures when passed back into `MutationTest`.

### REQ-03: Core Enums & Report Formats

- **Package & Barrel(s)**: `zuraffa_mutation_test` — `package:zuraffa_mutation_test/zuraffa_mutation_test.dart`
- **Target Example File(s)**: `example/bin/zuraffa_mutation_test_example.dart`
- **Public Surface Covered**: `MutationEngine`, `TestSelection`, `UntestedPolicy`, `ReportFormat`
- **Scenario to Implement**: Enumerate and validate every value of `MutationEngine`, `TestSelection`, `UntestedPolicy`, and `ReportFormat` (`HTML`, `MARKDOWN`, `XML`, `JUNIT`, `XUNIT`, `JSON`, `ALL`, `NONE`).
- **Assertions Required**:
  - `MutationEngine.values` contains both `regex` and `ast`.
  - `TestSelection.values` contains both `none` and `imports`.
  - `UntestedPolicy.values` contains both `fullSuite` and `skip`.
  - `ReportFormat.values` includes `HTML`, `MARKDOWN`, `XML`, `JUNIT`, `XUNIT`, `JSON`, `ALL`, and `NONE`.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Confirm enum names match CLI option parsing in `bin/mutation_test.dart` (no drift between programmatic API and CLI flags).

### REQ-04: AST Rule Catalog & Dart Validation

- **Package & Barrel(s)**: `zuraffa_mutation_test` — `package:zuraffa_mutation_test/zuraffa_mutation_test.dart`
- **Target Example File(s)**: `example/bin/zuraffa_mutation_test_example.dart`
- **Public Surface Covered**: `AstRuleIds`, `AstRuleDefinition`, `astRuleDefinitions`, `validateDartSource`
- **Scenario to Implement**: Inspect every `AstRuleDefinition` in `astRuleDefinitions`, verifying unique `builtin.ast.*` identifiers matching `AstRuleIds`. Pass valid Dart source (including modern Dart 3 syntax) AND intentionally malformed Dart source through `validateDartSource`.
- **Assertions Required**:
  - Every `AstRuleDefinition` has a non-empty `builtin.ast.*` ID and no duplicates exist.
  - `validateDartSource` accepts valid Dart source without error.
  - `validateDartSource` fails on malformed Dart source and names the file/parse diagnostic.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Probe a file with invalid UTF-8 / truncated braces to verify `validateDartSource` fails loudly with a diagnostic naming the file rather than returning silently.

### REQ-05: AST Mutation Generation & Pattern Matching

- **Package & Barrel(s)**: `zuraffa_mutation_test` — `package:zuraffa_mutation_test/zuraffa_mutation_test.dart`
- **Target Example File(s)**: `example/bin/zuraffa_mutation_test_example.dart`
- **Public Surface Covered**: `AstMatch`, `AstReplacement`, `AstPattern`, `createAstMutations`
- **Scenario to Implement**: Construct a Dart source snippet containing: (a) an import directive, (b) a doc comment containing `a + b == c`, (c) a string literal `'webview-session'`, (d) a `RegExp(r'[A-Za-z0-9+/=]')`, (e) an annotation, and (f) executable `if (a == b && c > 0) { return a + b; }`. Run `AstPattern` matching (inspecting `AstMatch` spans and `AstReplacement` substitutions) and `createAstMutations` (including disabling one rule id via config).
- **Assertions Required**:
  - Zero generated `AstMatch` / `AstReplacement` entries touch comments, imports, annotations, or string/regex literals.
  - Executable operators/conditions generate expected AST mutations with accurate byte offsets.
  - Disabling a specific `builtin.ast.*` rule removes its mutations cleanly while preserving others.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Probe interpolated strings (`'sum=${a + b}'`) to verify AST handling matches the documented contract (mutating executable expressions or skipping safely without producing invalid syntax).

### REQ-06: Programmatic `MutationTest` Dry Census & Built-in/Custom Rules

- **Package & Barrel(s)**: `zuraffa_mutation_test` — `package:zuraffa_mutation_test/zuraffa_mutation_test.dart`
- **Target Example File(s)**: `example/bin/zuraffa_mutation_test_example.dart`
- **Public Surface Covered**: `MutationTest`
- **Scenario to Implement**: Inside the temp sample Dart package, instantiate `MutationTest` with `dry: true`, `quiet: true`, and `allowLocalFull: true` (and separately with `changedSince: 'HEAD'`). Run dry census with: (a) default `MutationEngine.regex`, (b) `MutationEngine.ast`, (c) `excludeStrings: true`, and (d) a custom XML `ruleFiles` document with `builtinRules: false` vs `builtinRules: true`.
- **Assertions Required**:
  - Dry runs count mutants accurately without modifying any source file on disk or invoking test commands.
  - AST engine produces valid mutations on `lib/calc.dart` while ignoring comment/string literals.
  - Passing `ruleFiles` with `builtinRules: false` applies only the custom rule set.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Verify `MutationTest` with neither `allowLocalFull: true` nor `changedSince` throws/fails before mutating sources when `GITHUB_ACTIONS` is unset.

### REQ-07: Programmatic `MutationTest` Live Sweep, All Formats & Determinism

- **Package & Barrel(s)**: `zuraffa_mutation_test` — `package:zuraffa_mutation_test/zuraffa_mutation_test.dart`
- **Target Example File(s)**: `example/bin/zuraffa_mutation_test_example.dart`
- **Public Surface Covered**: `MutationTest`, `ReportFormat`
- **Scenario to Implement**: Run `MutationTest` live against the temp sample Dart package's tiny `lib/calc.dart` (with a fast deterministic test script verifying both killed 100% pass returning `true` and an intentionally weak test leaving a survivor returning `false`). Generate `ReportFormat.ALL` and run `ReportFormat.JSON` twice with `deterministic: true`.
- **Assertions Required**:
  - Strong test suite returns `true` (all mutants killed); weak test suite returns `false` (survivor detected) and records survivor metadata on `reporter`.
  - `ReportFormat.ALL` emits HTML, xUnit/JUnit, JSON, Markdown, and XML report artifacts in `outputPath`.
  - Two `deterministic: true` JSON runs over identical inputs produce **byte-identical** JSON files.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Probe a mutant run failing mid-execution or returning survivor to confirm the original `lib/calc.dart` bytes are restored intact afterwards.

### REQ-08: Selection, Policies, Per-Test Coverage & LCOV Filtering

- **Package & Barrel(s)**: `zuraffa_mutation_test` — `package:zuraffa_mutation_test/zuraffa_mutation_test.dart`
- **Target Example File(s)**: `example/bin/zuraffa_mutation_test_example.dart`
- **Public Surface Covered**: `MutationTest`, `TestSelection`, `UntestedPolicy`
- **Scenario to Implement**: Configure the temp sample Dart package with `lib/calc.dart` (imported by `test/calc_test.dart`) and `lib/untested.dart` (imported by no test), plus an `lcov.info` marking one line hit and one line zero-hit. Run `MutationTest` with:
  1. `selectTests: TestSelection.imports`, `untestedPolicy: UntestedPolicy.skip` (verifies `lib/untested.dart` mutants are reported as uncovered without running the suite).
  2. `selectTests: TestSelection.imports`, `untestedPolicy: UntestedPolicy.fullSuite`, `alwaysRunTests: ['test/calc_test.dart']`.
  3. `coverage: lcovPath` (skips zero-hit instrumented line).
  4. `writePerTestCoverage: jsonPath`, followed by a second run reading `perTestCoverage: jsonPath` with `failFastTests: true`.
- **Assertions Required**:
  - `TestSelection.imports` + `UntestedPolicy.skip` avoids executing `test/calc_test.dart` for `lib/untested.dart`.
  - LCOV zero-hit lines are conservatively excluded while unlisted files/lines remain included.
  - `writePerTestCoverage` emits valid JSON map (`file -> line -> [{path, durationMs, kills}]`) consumed cleanly on the replay run.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Verify a missing line entry in `perTestCoverage` falls back to file-level suite selection rather than skipping the mutant.

### REQ-09: Caching, Resume Journal, Bail, Parallel & Sandbox

- **Package & Barrel(s)**: `zuraffa_mutation_test` — `package:zuraffa_mutation_test/zuraffa_mutation_test.dart`
- **Target Example File(s)**: `example/bin/zuraffa_mutation_test_example.dart`
- **Public Surface Covered**: `MutationTest`
- **Scenario to Implement**: Against the temp sample Dart package, exercise:
  1. `cacheDirectory` write run followed by `cacheReadOnly: true` replay run (verifying cache hits without re-running tests).
  2. `resumeFile` checkpoint journal resume over the same input.
  3. `maxSurvivors: 1` (bail) on a file with multiple survivors — confirm sweep stops early.
  4. `concurrency: 2` with `sandbox: true` — confirm isolated temp sandboxes and original working tree untouched.
  5. `schemata: true` dry/smoke run confirming fallback or schemata execution completes cleanly.
- **Assertions Required**:
  - Cache replay matches original verdicts and does not write new files when `cacheReadOnly: true`.
  - `maxSurvivors: 1` stops after at most 1 surviving mutant instead of exhausting the remaining plan.
  - Parallel `sandbox: true` leaves original source bytes untouched and produces consistent mutant results.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Probe editing an unrelated file outside a mutant's import closure when `selectTests: TestSelection.imports` + `cacheDirectory` are active, verifying scoped cache invalidation.

### REQ-10: Compatibility Shim Barrel Smoke Test

- **Package & Barrel(s)**: `zuraffa_mutation_test` — `package:zuraffa_mutation_test/mutation_test.dart`
- **Target Example File(s)**: `example/bin/compat_barrel_check.dart` (imported and invoked by `example/bin/zuraffa_mutation_test_example.dart`)
- **Public Surface Covered**: All 20 primary symbols re-exported via `package:zuraffa_mutation_test/mutation_test.dart`: `builtinThresholds`, `builtinMutationRules`, `fullXMLFile`, `dartExcludeStringsConfiguration`, `dartDefaultConfiguration`, `MutationEngine`, `AstRuleIds`, `AstRuleDefinition`, `AstMatch`, `AstReplacement`, `AstPattern`, `astRuleDefinitions`, `createAstMutations`, `validateDartSource`, `TestSelection`, `UntestedPolicy`, `ReportFormat`, `MutationTest`, `mutationTestVersion`, `createLicenseText`
- **Scenario to Implement**: Put a dedicated helper file importing ONLY `package:zuraffa_mutation_test/mutation_test.dart` (never `zuraffa_mutation_test.dart`) that references and exercises every single re-exported symbol — including constructing `MutationTest`, calling `createAstMutations`, `validateDartSource`, XML helpers, enums, `mutationTestVersion`, and `createLicenseText`.
- **Assertions Required**:
  - Compiles cleanly under `dart analyze --fatal-infos` with zero imports from `zuraffa_mutation_test.dart`.
  - Every symbol produces results identical to the primary barrel.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Detect any accidental `show`/`hide` omission if `lib/mutation_test.dart` is ever refactored away from a full re-export.

### REQ-11: `mutation_test` CLI Subprocess

- **Package & Barrel(s)**: `zuraffa_mutation_test` — `bin/mutation_test.dart` (`mutation_test`)
- **Target Example File(s)**: `example/bin/zuraffa_mutation_test_example.dart`
- **Public Surface Covered**: `bin/mutation_test.dart` (`mutation_test`)
- **Scenario to Implement**: Invoke `dart ../bin/mutation_test.dart` as a subprocess in the temp sample Dart package (clearing `GITHUB_ACTIONS` where testing local scope policy) covering:
  1. `--version` (exit `0`), `--about` (exit `0`), `--help` (exit `0`), `-s` (exit `0`, valid XML), `-g` (exit `0`, valid XML).
  2. `--dry --engine=ast <config.xml>` (exit `0`, prints mutant count).
  3. Local full-scope run without `--changed-since` / `--allow-local-full` (exit `2`, stderr diagnostic, no file mutated).
  4. `--changed-since HEAD <config.xml>` (empty change set -> exit `0` no-op).
  5. `--allow-local-full --shard 1/2 -f json --deterministic <config.xml>` and `--shard 2/2` (exit `0` on strong suite).
  6. Weak suite returning survivor -> exit `1`.
  7. Invalid `--concurrency 0`, invalid `--shard 9/2`, and invalid `--max-survivors 0` -> exit `2`.
- **Assertions Required**:
  - Exit codes adhere strictly to `0` pass, `1` survivor/threshold fail, `2` usage/config error.
  - Errors write to `stderr`; reports/help/XML write to `stdout`.
  - Local unguarded run leaves temp fixture untouched.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Probe `example/config.xml` dry run with `-d` against the repo's existing fixtures (read-only, zero mutations) to confirm legacy fixtures still parse cleanly under v2.0.10.

### REQ-12: `zuraffa_mutation_test` CLI Subprocess & Parity

- **Package & Barrel(s)**: `zuraffa_mutation_test` — `bin/zuraffa_mutation_test.dart` (`zuraffa_mutation_test`)
- **Target Example File(s)**: `example/bin/zuraffa_mutation_test_example.dart`
- **Public Surface Covered**: `bin/zuraffa_mutation_test.dart` (`zuraffa_mutation_test`)
- **Scenario to Implement**: Invoke `dart ../bin/zuraffa_mutation_test.dart` as a subprocess alongside `bin/mutation_test.dart` over the same temp sample Dart package for `--version`, `--help`, `-s`, `--dry --engine=ast`, local full-scope refusal (exit `2`), passing sweep (exit `0`), and surviving sweep (exit `1`), diffing stdout/stderr/exit codes for exact parity.
- **Assertions Required**:
  - Exit codes match `mutation_test` identically (`0`, `1`, `2`).
  - `--version` and `-s` stdout output are byte-identical between `mutation_test` and `zuraffa_mutation_test`.
- **Battle-Test Probes (Likely Real Gaps)**:
  - Verify `bin/zuraffa_mutation_test.dart` delegates all arguments intact (including `--` separators and multi-options like `-r` / `--always-run-tests`) without truncation.

## 5. Public API Coverage Accounting

Per-package, per-barrel accounting proving 100% coverage of BOTH barrels (`20 / 20` primary symbols each) and BOTH CLI executables.

| Package | Barrel / Entrypoint | Total Symbols | Primary Symbols | Zorphy Companions (Parents) | Covered by REQs | Unaccounted |
| ------- | ------------------- | ------------- | --------------- | --------------------------- | --------------- | ----------- |
| `zuraffa_mutation_test` | `zuraffa_mutation_test.dart` (`configuration`: 5) | 5 | 5 | 0 (0) | `REQ-02` | `0` |
| `zuraffa_mutation_test` | `zuraffa_mutation_test.dart` (`core`: 11) | 11 | 11 | 0 (0) | `REQ-03..REQ-05`, `REQ-08` | `0` |
| `zuraffa_mutation_test` | `zuraffa_mutation_test.dart` (`reports`: 1) | 1 | 1 | 0 (0) | `REQ-03`, `REQ-07` | `0` |
| `zuraffa_mutation_test` | `zuraffa_mutation_test.dart` (`src`: 3) | 3 | 3 | 0 (0) | `REQ-01`, `REQ-06..REQ-09` | `0` |
| `zuraffa_mutation_test` | **Barrel subtotal (`zuraffa_mutation_test.dart`)** | **20** | **20** | **0 (0)** | `REQ-01..REQ-09` | **`0`** |
| `zuraffa_mutation_test` | `mutation_test.dart` (compatibility shim; re-exports all 20) | 20 | 20 | 0 (0) | `REQ-01`, `REQ-10` | `0` |
| `zuraffa_mutation_test` | `bin/mutation_test.dart` (`mutation_test`) | 1 CLI | 1 CLI | 0 (0) | `REQ-11` | `0` |
| `zuraffa_mutation_test` | `bin/zuraffa_mutation_test.dart` (`zuraffa_mutation_test`) | 1 CLI | 1 CLI | 0 (0) | `REQ-12` | `0` |

> **Scanner discrepancy note**: Both `lib/zuraffa_mutation_test.dart` and `lib/mutation_test.dart` also export `parseConcurrency` from `src/core/concurrency.dart`, which is omitted from the 20-symbol scan JSON. It is additionally exercised in `REQ-01`.

## 6. Gap & Workaround Log

Appended in real time by `package-example-build` whenever a real package or ecosystem misfire is discovered and filed via `/oracle-create-issue`.

| Req ID | Owning Repo | Misfire Summary | Issue (`/oracle-create-issue`) | Workaround / Status |
| ------ | ----------- | --------------- | ------------------------------ | ------------------- |
| REQ-08 | `arrrrny/zuraffa_mutation_test` | Baseline `checkTests()` passes literal `{tests}` placeholder to command instead of expanding test roots | https://github.com/arrrrny/zuraffa_mutation_test/issues/90 | RESOLVED (#100): example fixture runner resolves #90-expanded roots to concrete test files; literal-`{tests}` workaround removed |
| REQ-11 | `arrrrny/zuraffa_mutation_test` | CLI `--dry` exits `1` when planned mutation count > 0 | https://github.com/arrrrny/zuraffa_mutation_test/issues/91 | RESOLVED (#95): the example asserts strict exit `0` for `--dry` with planned mutations > 0 and for the legacy `example/config.xml` dry run; the relaxed exit `0`/`1` fallback and the `.workarounds/dry-exit-code` record are removed; see `example/bin/zuraffa_mutation_test_example.dart` |
| REQ-11 | `arrrrny/zuraffa_mutation_test` | Invalid `--concurrency` writes error message to `stdout` instead of `stderr` | https://github.com/arrrrny/zuraffa_mutation_test/issues/92 | RESOLVED (#94): the example asserts empty `stdout` and the `Invalid value for --concurrency` diagnostic on `stderr` for invalid `--concurrency`; the stdout fallback and the `.workarounds/concurrency-error-stdout` record are removed; see `example/bin/zuraffa_mutation_test_example.dart` |
