# Bug Assessment: Invalid --concurrency writes error message to stdout instead of stderr

- **Slug**: invalid-concurrency-stdout
- **Created**: 2026-12-27T00:00:00Z
- **Source**: https://github.com/arrrrny/zuraffa_mutation_test/issues/92 (pasted text from issue body)
- **Verdict**: valid
- **Severity**: low

## Report (verbatim or summarized)

Issue #92, arrrrny/zuraffa_mutation_test. Expected: all CLI argument-parsing
errors write their diagnostic message to stderr (alongside the usage text) and
exit 2. Actual: passing an invalid `--concurrency` value (such as
`--concurrency 0`) writes the error message to stdout via `print(...)` while
usage text goes to stderr.

Reproduced on master (clone of arrrrny/zuraffa_mutation_test @ 99c80be-era tree):
`dart run bin/mutation_test.dart --concurrency 0` → EXIT=2, stdout carries
`Error while parsing command line arguments:\n  Invalid value for
--concurrency: "0" (expected an integer >= 1 or "auto")`, stderr carries only
the usage text.

## Symptom

CLI parse errors must report on stderr with exit 2 (consistent with every
other parse-error path: `--shard`, `--max-survivors`, `--format`). The
`--concurrency` path reports on stdout instead, so pipelines that capture
stderr (or parse stdout as clean data) see the diagnostic in the wrong stream.

## Reproduction

1. `dart run bin/mutation_test.dart --concurrency 0`
2. Observe exit code 2 with the diagnostic on stdout and usage on stderr.

## Suspected Code Paths

- `bin/mutation_test.dart:327-334` — the `--concurrency` parse-failure branch
  calls `print(...)` then `printUsage(parser, 2)` instead of
  `handleCommandLineError(parser, ...)`.
- `bin/mutation_test.dart:437` — `handleCommandLineError` writes the message
  via `stderr.writeln` then calls `printUsage(parser, 2)`; this is the helper
  the other parse-error branches use.

## Root Cause Hypothesis

High confidence. The `--concurrency` branch was wired up before the
`handleCommandLineError` helper (or bypassed it) and uses `print(...)` for the
diagnostic while delegating only the usage text to stderr. The other argument
parse errors (`--shard`, `--max-survivors`, `--format`) already go through
`handleCommandLineError`. This is a stream-routing defect, not a behavior
change: the message text and exit code are correct, only the stream is wrong.

## Proposed Remediation

**Preferred**: replace the `print(...)` + `printUsage(parser, 2)` pair at
`bin/mutation_test.dart:327-334` with a single
`handleCommandLineError(parser, 'Invalid value for --concurrency: "${argResults[concurrency]}" (expected an integer >= 1 or "auto")')`
call, so the diagnostic and usage both go to stderr and the process exits 2.
Smallest diff, no behavior change beyond the stream.

**Files likely to change**:
- `bin/mutation_test.dart` (the `--concurrency` parse-failure branch)
- a CLI regression test (e.g. `test/cli_test.dart`) asserting exit 2, empty
  stdout, and the diagnostic + usage on stderr

**Tests to add or update**:
- A CLI test that runs `dart run bin/mutation_test.dart --concurrency 0`
  (and ideally a non-numeric value) and asserts: exit code 2, stdout empty,
  stderr contains `Invalid value for --concurrency` and the usage text.

## Risks & Considerations

- The fix must not alter the exit code (2) or the message text — only the
  stream. Downstream scripts keying on the message must keep matching.
- Both executables (`bin/mutation_test.dart`, `bin/zuraffa_mutation_test.dart`)
  share `main` in `mutation_test.dart`, so the fix covers both.
- No API/CLI surface change otherwise.

## Open Questions

- [NEEDS CLARIFICATION: none — the issue is explicit about the expected
  behavior and the exact replacement call.]
