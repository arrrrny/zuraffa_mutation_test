# TDD Verification — 008-explicit-local-full

verified_at: 8448dd3
suite_command: dart test -j 1
suite_result: 519/519 passed
verified_by: zfa tdd verify --branch --base origin/master --no-tasks
result: PASS_WITH_GAPS with explicit test-after waiver (2026-12-20)

## Audit

`zfa tdd verify --branch --base origin/master --no-tasks` exited 0 and reported:

- `SAME_COMMIT` for `lib/src/configuration/configuration.dart`, `lib/src/core/local_scope_policy.dart`, `lib/src/core/test_runner.dart`, and `lib/src/mutation_test.dart`.
- `PASS_WITH_GAPS (0/4 lib file(s) test-first, base origin/master, head 8448dd3)` because behavior and tests were assembled in one commit.

**test-after waiver** (2026-12-20, fleet rule): the four files above have behavioral contracts and captured RED evidence, but the auditor cannot establish test-first ordering from the single assembled commit. This is not represented as strict test-first compliance. The PR body carries the same waiver.

## RED evidence preserved outside Git history

- `/tmp/issue-42-red-policy.log`: default local full invocation returned exit 0 instead of the required refusal; `--allow-local-full` and `--changed-since` were unknown options.
- `/tmp/issue-42-red-library-real.log`: direct API contract failed to compile because `allowLocalFull` did not exist.
- `/tmp/issue-42-red-worker.log`: sandbox changed-scope case returned exit 2 at `TestRunner._start` before the authorization carrier was propagated.
- Recovered `bash-3imvdfvk` output: two changed-scope CLI cases failed at the real process boundary.

## GREEN evidence

- `/tmp/issue-42-core-final-2.log`: 6/6 direct runner/API contracts passed, including explicit allowance, changed-scope propagation, and forged-hosted refusal.
- `/tmp/issue-42-cli-final-2.log`: 16/16 CLI cases passed before the external five-minute wrapper stopped the final case; `/tmp/issue-42-help-version-final.log`: that final help/version case passed independently.
- `/tmp/issue-42-sandbox-portable.log`: sandbox changed-scope case passed independently with the portable working directory.
- `/tmp/issue-42-full-unit-serial.log`: final `dart test -j 1`, exit 0, 519/519 passed.
- `dart format --output=none --set-exit-if-changed .`: 120 files, 0 changed.
- `dart analyze`: No issues found.
- Shared gate report-only check in `/tmp/zmg-daily-full-ci`: `dart test -j 2 test/engine_options_test.dart --plain-name 'grades the schema emitted by zuraffa_mutation_test 2.0.0'` passed. Its existing `--engine-arg` path forwards explicit scope flags to the engine subprocess.
- Real shared-gate subprocess smoke against this branch and `/tmp/zmg-daily-full-ci`: default invocation -> `/tmp/issue-42-gate-default.log`, exit 2, actionable refusal, no spawned marker, unchanged source. Explicit `--engine-arg=--allow-local-full` -> `/tmp/issue-42-gate-allowed-3.log`, exit 0, one mutant killed, marker present, source restored.

No standalone full local mutation sweep was run. Invalid or superseded attempts are identified in `cycle-log.md` and are not counted as green evidence.
