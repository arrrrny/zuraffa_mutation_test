# Chore Issue: Harden code quality, strict typing, CLI exit codes, and API immutability to A+ standards

- **Slug**: a-plus-hardening
- **Fetched**: 2026-12-19
- **Issue**: 12
- **URL**: https://github.com/arrrrny/zuraffa_mutation_test/issues/12
- **State**: open
- **Author**: arrrrny (Ahmet TOK)
- **Labels**: enhancement

## Body

To rely on `mutation_test` as foundational infrastructure across an entire package ecosystem, its code quality and CLI contract need to be raised from C+/B- to A+:

1. **Non-standard CLI exit codes** (`bin/mutation_test.dart`):
   - `exit(-1)` wraps to **`255`** on POSIX instead of `1`, colliding with crash/signal conventions (`0` = pass, `1` = quality gate failed / surviving mutants, `2` = CLI/configuration/runtime error).
   - `printUsage(parser)` on an unsupported format branch defaults to exit code 0.
   - `handleCommandLineError`, `handleProcessingError`, `printHelp`, and `printUsage` type `parser` as `dynamic` instead of `ArgParser`.
2. **Weak analyzer & lint configuration** (`analysis_options.yaml`): only `package:lints/recommended.yaml`; missing `strict-casts`, `strict-inference`, `strict-raw-types`, `unawaited_futures`, `discarded_futures`, `cancel_subscriptions`, `close_sinks`, `prefer_final_locals`, `unused_import: error`, `dead_code: error`.
3. **Mutable public state & `late` footguns**: `MutationTest`, `Configuration`, `Command`, `FileMutationResults`, `ReportData` expose mutable public fields and `late` members; `catch (e)` drops stack traces and does not distinguish `MutationError` from unexpected failures.

## Proposed Solution (from the issue)

1. Enable strict analysis + CI gates (`--fatal-infos`, format check, tests).
2. Standardize CLI exit codes (0/1/2), replace `dynamic parser` with `ArgParser`, errors to stderr.
3. Tighten core API immutability (final fields, unmodifiable views) and preserve stack traces when wrapping errors.

## Acceptance Criteria

- [ ] `analysis_options.yaml` enables `strict-casts: true`, `strict-inference: true`, `strict-raw-types: true`, `unawaited_futures`, `discarded_futures`, `cancel_subscriptions`, `close_sinks`, `prefer_final_locals`, `unused_import: error` / `dead_code: error`.
- [ ] `dart analyze --fatal-infos` and `dart format --output=none --set-exit-if-changed .` pass with zero issues across `bin/`, `lib/`, `test/`.
- [ ] All `dynamic` parameters in `bin/mutation_test.dart` are replaced with concrete types (`ArgParser`), and CLI error diagnostics write to `stderr`.
- [ ] CLI exit codes are clean and documented (0 pass, 1 undetected mutants / below threshold, 2 usage/config/processing error — no `exit(-1)`/`255`), with unit/process tests pinning each exit code.
- [ ] Core data models (`MutatedCode`, `MutatedLine`, `TargetFile`, `TestReport`, `Command`) use `final` fields and unmodifiable views where applicable without breaking public library consumers.
- [ ] All existing and new tests pass cleanly under `dart test`.

## Comments

None.
