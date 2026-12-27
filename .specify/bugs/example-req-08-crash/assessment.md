# Bug Assessment: example REQ-08 crashes on master's fixed #90 ({tests} expansion)

- **Slug**: example-req-08-crash
- **Created**: 2026-12-27T18:30:00Z
- **Source**: https://github.com/arrrrny/zuraffa_mutation_test/issues/100 (paste of the issue body)
- **Verdict**: valid
- **Severity**: high (blocks the PR #97 merge; merge task c640de0f locked on it)

## Report (verbatim/condensed)

Merge task c640de0f for PR #97 locked on the example REQ-08 red. The merge result
(PR #97 head 45e479d + master 3ac60e5, which carries #90 "expand {tests} placeholder
on baseline runs", commit 23e9fde) does not pass its own example verification:
`example/bin/zuraffa_mutation_test_example.dart` REQ-08 crashes with
"Running the test commands failed with unmodified code! Aborting." at
`MutationTest.checkTests`. REQ-01..07 pass; REQ-08 crashes (exit 255). Happens with
the example's stale #90 workaround AND with it removed. `ci__analyze` was additionally
red on `dart format` for the example file (Dart 3.14). Hosted CI does not run the example.

## Symptom

REQ-08's `UntestedPolicy.skip` run crashes in `checkTests` because the baseline test
command, after #90 expands the `{tests}` placeholder to the bare directory root `test`,
is executed by the example's custom fixture runner (`tool/run_tests.dart`, embedded in
the example) which expects concrete test FILES and cannot run a directory → the baseline
fails → `checkTests` aborts. Additionally, REQ-08's log assertion requires the literal
`{tests}` in the fixture-runner log — pre-#90 behavior that is incompatible with the fixed
expansion — so the example must be updated to work with #90's fixed expansion.

## Reproduction

On the merge result (master@ba34ea7 with #90 + PR #97 example):

```
cd example && dart pub get && dart run bin/zuraffa_mutation_test_example.dart
```

Observed (exit 255):

```
[PASS] REQ-01 ... REQ-07
Unhandled exception:
Error: Running the test commands failed with unmodified code! Aborting.
#0 MutationTest.checkTests (lib/src/mutation_test.dart:543)
#2 _runReq08 (.../zuraffa_mutation_test_example.dart:974)
```

With the skip run verbose (`quiet: false`), the failing baseline command is:

```
FAILED: Command: ".../dart tool/run_tests.dart --log=req08_skip.log test"
Exit code: 1 (expected 0)   stdout: ""   stderr: ""
```

i.e. #90 expanded `{tests}` → `test` (a directory), which the fixture runner cannot run.

## Suspected Code Paths

- `example/bin/zuraffa_mutation_test_example.dart` — embedded fixture-runner source
  (raw string written to the temp project's `tool/run_tests.dart`, ~line 485) and the
  REQ-08 skip assertion (~line 988) that demands the literal `{tests}`.
- `lib/src/core/test_selection.dart` (`#90`, commit 23e9fde) — `commandForFullSuite`
  expands `{tests}` to the command's roots; `_testArguments` falls back to the bare
  `test` directory root when no concrete root argument is present.
- `lib/src/mutation_test.dart:543` — `checkTests` aborts when the baseline (expanded)
  command is not `Undetected`.

## Root Cause Hypothesis

#90 expands `{tests}` on baseline/full-suite runs to the command's test roots; when the
command declares no concrete root argument, the root falls back to the bare `test`
DIRECTORY. The example's test command is a custom fixture runner (`tool/run_tests.dart`)
that treats each target as a test FILE, so receiving the directory `test` makes it fail
(`dart test` on a directory) → `checkTests` aborts. Separately, REQ-08's assertion
(`skipLines.every((line) => line == '{tests}')`) pins the pre-#90 literal in the log,
which the fixed expansion can never produce. Confidence: high (reproduced exactly; the
failing expanded command and the assertion are both visible in the tree).

## Proposed Remediation

Update the EXAMPLE (it lives on PR #97, the merge target; master has no example):
1. Fixture runner: resolve test targets to concrete test FILES — expand a directory
   target (the #90-expanded `test` root) and the `{tests}` placeholder to the root's
   `*_test.dart` files, and log the resolved files. Explicit-file targets unchanged.
2. REQ-08 skip assertion: replace the literal-`{tests}` assertion with a correct check
   under #90 — the baseline ran exactly once, expanded to real test files, with no
   per-mutant re-runs for the untested file (retain `totalNotCovered == totalMutations`).
3. `dart format` the example file (clears the `ci__analyze` format red).

Preferred fix keeps #90's expansion as intended (expand to the root) and makes the
example's custom runner robust to it; no lib/ change needed.

## Files likely to change

- `example/bin/zuraffa_mutation_test_example.dart` (fixture runner string + REQ-08 assertion)

## Tests to add or update

- REQ-08 skip assertion updated to the fixed-expansion behavior (fail-before/pass-after:
  crashes before, green after).

## Risks & Considerations

- The fixture runner is shared by REQ-01..07; directory/`{tests}` resolution must not
  change explicit-file behavior. Verify the FULL example (REQ-01..12) stays green.
- The example is PR #97 content; the fix lands on PR #97's branch (the merge target),
  not master (master has no example).

## Open Questions

- none blocking; the merge task c640de0f should re-gate and merge PR #97 after this fix.
