# Plan: 008-explicit-local-full

## Context

Full local mutation currently starts through both `bin/mutation_test.dart` and the public `MutationTest` API. The process boundary in `TestRunner` is the final common guard, including sandbox workers, which receive the same parsed `Configuration` as the primary runner.

## Design

1. Add `MutationScopeDecision` to core with three states: Git-proven changed files, explicit local full consent, and hosted execution. Changed-file sets are immutable after construction.
2. Add `MutationTest(allowLocalFull:, changedSince:)`. `runMutationTest`, `count`, and `plan` resolve one decision before parsing inputs. Local execution without either option fails; hosted execution and dry census without changed-scope selection retain their existing behavior.
3. Resolve changed files from the merge base of the supplied Git ref and HEAD, then include committed changes, working-tree edits, and untracked files. Filter each parsed configuration to those repository-relative paths. Empty selected scopes are successful no-ops.
4. Carry the decision on `Configuration`. `TestRunner` checks it immediately before `Process.start`, so direct runner calls and sandbox workers cannot bypass the engine decision.
5. Export the API option types from the existing public barrel. Existing constructor calls remain source-compatible; actual local execution now requires explicit scope consent.
6. Document changed-scope automation, deliberate full local opt-in, hosted behavior, and direct API migration in README, PUBLISH, and CHANGELOG.

## Compatibility and risks

- This is a behavioral breaking change for unattended local full runs even though existing constructor and CLI forms still compile. The original plan required a new major version, not an unannounced patch to 2.0.0; the operator explicitly overrode that recommendation and released it as 2.0.1 (#44), with the breaking behavior and migration called out in CHANGELOG and README.
- Git path normalization must handle absolute and relative configuration paths consistently. A filename alone never grants scope.
- The guard belongs at `Process.start`, not only in CLI parsing, because library and shared-gate callers can reach the runner directly.
- Tests use tiny fixture processes only. No repository-wide local mutation sweep is needed for this feature.

## Test strategy

Record RED before implementation for CLI refusal, explicit full, changed scope, hosted full, dry/help/version, and direct API/process-runner enforcement. Add a sandbox-worker regression after tracing worker creation. GREEN evidence uses the same focused commands. Finish with touched existing CLI/process suites, full analysis/format checks, and one deliberate full unit-test run; full mutation certification remains hosted.
