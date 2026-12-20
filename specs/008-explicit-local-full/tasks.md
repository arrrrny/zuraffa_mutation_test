# Tasks: 008-explicit-local-full

- [x] T1 Record RED contracts for default refusal, explicit full, changed scope, hosted full, non-mutating operations, and direct API enforcement.
- [x] T2 Add the sandbox-worker changed-scope regression and record its RED process-boundary failure.
- [x] B1 Add immutable scope decisions and Git-backed changed-file resolution.
- [x] B2 Authorize CLI and direct API runs once in `MutationTest`; filter changed configurations and handle empty scopes.
- [x] B3 Enforce the configuration decision immediately before every real `Process.start`, including sandbox workers.
- [x] B4 Preserve help, version, dry census, hosted full, and hosted sharded behavior.
- [x] D1 Update README, PUBLISH migration text, and CHANGELOG with CLI/API examples and version impact.
- [x] V1 Run focused policy, existing CLI/process, analyze, and format gates; record outputs.
- [ ] V2 Run one deliberate full unit suite and `zfa tdd verify --branch`; record results without a local full mutation sweep.
- [ ] V3 Commit, push, open the PR with 1:1 acceptance evidence, and settle the pool implementation task.
