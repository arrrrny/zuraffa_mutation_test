# Cycle Log: 008-explicit-local-full

Append only. Newest last. All mutation fixtures are tiny temporary projects; no repository-wide local mutation sweep was run.

## RED evidence

- `dart test -j 2 test/bin/local_scope_policy_test.dart test/core/local_scope_policy_test.dart` before the policy existed: `/tmp/issue-42-red-policy.log` — missing options and absent default refusal; 3 passed, 5 failed.
- Direct API contract before `allowLocalFull` existed: `/tmp/issue-42-red-library-real.log` — compile error for the missing named parameter.
- Initial engine/process implementation: `/tmp/issue-42-red-policy-expanded-2.log` and the recovered `bash-3imvdfvk` output — changed-scope CLI cases reached planning but `TestRunner._start` refused them before `Process.start`.
- Sandbox propagation contract: `dart test -j 1 test/bin/local_scope_policy_test.dart --plain-name 'BE-03 sandbox workers retain changed-scope authorization'` -> `/tmp/issue-42-red-worker.log` — expected exit 0, actual exit 2 at `TestRunner._start`.

## GREEN evidence

- CLI policy expansion before process-guard integration: `/tmp/issue-42-policy-expanded-2.log` — 11/11 passed.
- Existing intentional-full CLI fixtures with explicit consent: `/tmp/issue-42-existing-cli-2.log` — 13/13 passed.
- Sandbox authorization after carrying the decision on `Configuration`: the same focused command -> `/tmp/issue-42-green-worker.log` — `00:18 +1: All tests passed!`
- Direct runner/engine and CLI policy candidate: `dart analyze <touched files>` -> `No issues found!`; `dart test -j 2 test/core/local_scope_policy_test.dart test/bin/local_scope_policy_test.dart` -> `/tmp/issue-42-policy-final.log` — 16/16 passed, including direct refusal/allowance, engine refusal/allowance, changed scope, sandbox, hosted full, dry, help, and version.
- Final hosted-shard addition and complete acceptance run: `dart test -j 2 test/core/local_scope_policy_test.dart test/bin/local_scope_policy_test.dart` -> `/tmp/issue-42-policy-complete.log` — exit 0, 18/18 passed before the final hosted-decision hardening.
- Final direct runner/API probes after fixture isolation fixes: `dart test -j 1 -r expanded test/core/local_scope_policy_test.dart` — 6/6 passed, including changed-scope propagation and forged-hosted refusal.
- Final direct runner/API probes: `/tmp/issue-42-core-final-2.log` — 6/6 passed after portable working-directory fixes.
- Final CLI cases: `/tmp/issue-42-cli-final-2.log` — 16/16 passed before the five-minute wrapper stopped the last case; `/tmp/issue-42-help-version-final.log` — final help/version case passed independently. `/tmp/issue-42-sandbox-portable.log` — sandbox case passed independently after using `working-directory="."`.
- Final full unit suite: `dart test -j 1` -> `/tmp/issue-42-full-unit-serial.log` — exit 0, 519/519 passed. Repository-wide `dart format --output=none --set-exit-if-changed .` -> 120 files, 0 changed; `dart analyze` -> No issues found.

## Invalid verification attempts

- `/tmp/issue-42-policy-frozen.log` is not green evidence. Future-based `Process.run.timeout` wrappers could orphan children; fixture teardown then deleted their working directories, causing `PathNotFoundException` and cascading 30-second timeouts. The wrappers were removed, entrypoints and command working directories made absolute, and package:test timeouts retained. Direct probes were rerun independently and passed.
- A full-suite attempt stopped after documentation/guard edits is superseded and is not final evidence.

## Design correction recorded

The first guard lived only on a primary `TestRunner` boolean. Changed scope therefore failed at the process boundary and sandbox workers could lose consent. The final design resolves one immutable decision in `MutationTest`, stores it on `Configuration`, and checks it or direct `TestRunner.allowLocalFull` immediately before the real test `Process.start`.
