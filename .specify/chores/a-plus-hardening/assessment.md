# Chore Assessment: Harden code quality, strict typing, CLI exit codes, and API immutability to A+ standards

- **Slug**: a-plus-hardening
- **Created**: 2026-12-19
- **Source**: https://github.com/arrrrny/zuraffa_mutation_test/issues/12
- **Verdict**: in scope
- **Size**: medium

## Report

The issue asks for three A+ hardening work items: strict analyzer
configuration, a clean CLI exit-code contract with typed handlers and stderr
diagnostics, and tighter immutability in the core data models. All cited
locations verified: `exit(-1)` in `bin/mutation_test.dart` (wraps to 255),
`printUsage(parser)` default-exit-0 on the unsupported-format branch,
`dynamic parser` in the four handlers, `analysis_options.yaml` including only
`package:lints/recommended.yaml` (with `constant_identifier_names` disabled),
mutable public fields across `Command`/`TargetFile`/`TestReport`/`MutatedCode`
and `late` members on `MutationTest`.

## Summary

Raise analyzer strictness, standardize exit codes (0/1/2) with typed handlers
and stderr diagnostics, and make the core value models final/immutable where
consumers allow.

## Constitution Check

The repo constitution (`.specify/constitution.md`) is the spec-kit default;
this chore honors it — no feature semantics change, pure quality hardening.

## Affected Paths

- `analysis_options.yaml`
- `bin/mutation_test.dart` (exit codes, typed handlers, stderr)
- `lib/src/core/commands.dart`, `lib/src/core/mutated_code.dart` (in
  `mutation.dart`), `lib/src/core/mutated_line.dart`,
  `lib/src/core/range.dart`, `lib/src/core/test_runner.dart` (TestReport),
  `lib/src/configuration/configuration.dart` (TargetFile views)
- `.github/workflows/*` (CI gates)
- `test/` (exit-code process tests)

## Proposed Approach

1. **Analyzer first** (mechanical): add the strict lints; fix every finding
   until `dart analyze --fatal-infos` is clean.
2. **CLI contract**: `exit(2)` on usage/config/processing errors,
   `exit(1)` when the gate fails (surviving mutants / below threshold),
   `exit(0)` on pass; `ArgParser`-typed handlers; diagnostics to `stderr`;
   document the codes in the README and `--help`. Process tests pin all
   three codes.
3. **Immutability sweep**: `final` fields + `List.unmodifiable` views on the
   value models named in the issue, keeping public constructors compatible;
   no behavior change.

## Risks & Considerations

- `strict-casts`/`strict-inference` may surface real latent type bugs — fix
  them, never `// ignore:` them away.
- Exit-code change is a CLI behavior change: consumers scripting the old
  `255` must be told — the README documents the new contract (drop-in
  replacement concern for zuraffa_core/codegen/zorphy CI).
- Immutability must not break the pub API used by the consumer packages;
  only additive narrowing (final fields are source-compatible for readers).

## Open Questions

- None blocking; exit-code semantics are specified by the issue itself.
