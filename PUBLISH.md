# Publishing zuraffa_mutation_test

`zuraffa_mutation_test` is published to pub.dev from a developer machine by
`scripts/release.sh`. There is no CI publishing: the GitHub `Release`
workflow only compiles the per-platform binaries and attaches them to the
GitHub release that the script creates.

## What the script does

```bash
scripts/release.sh development   # rehearsal: release gate + pub dry-run, ships nothing
scripts/release.sh staging       # same as development (pub.dev has no staging tier)
scripts/release.sh production    # release gate, then publish, tag, GitHub release, verify
scripts/release.sh production --skip   # fast path: skip the gate, keep preflight + publish/tag/release/verify
```

The forklift publish lane runs the same script from a task clone:
`./publish.sh arrrrny/zuraffa_mutation_test --env <environment>`. Inside the
lane, run the script under the hard timeout with room for the full suite:

```bash
scripts/bounded-command.sh --timeout 7200 -- ./scripts/release.sh <environment>
```

The version is never edited by the script. A release is prepared in a PR:
bump `version:` in `pubspec.yaml`, prepend the `## X.Y.Z` section to
`CHANGELOG.md`, let the pool merge it. The release commit is therefore
always an ancestor of `master`, and `production` refuses to run otherwise.

### Release gate (every environment, before anything leaves the machine)

The fleet's hard rule: a release is proven only by CI's clean checkout, never
by the maintainer's machine. The script makes a pristine `git clone` of the
exact release commit (no `.dart_tool/`, no local overrides, no untracked
files) and runs the steps of `.github/workflows/dart.yml` in the same order:

1. `dart pub get --enforce-lockfile` (the lockfile is tracked)
2. `dart format --output=none --set-exit-if-changed .`
3. `dart analyze`
4. `dart test` (the full suite; the long step — budget 30+ minutes on a loaded host)
5. `dart compile exe bin/mutation_test.dart`, then `--version` and `--help`
6. `dart pub publish --dry-run` (what pub.dev will accept, without uploading)

Any failure aborts before the push and before `dart pub publish`. The gate
tree is kept on failure (`gate tree kept for inspection: …`).

Flaky tests: the suite has timing- and process-kill tests that flake under
host load. When the full run is red, the script re-runs ONLY the failing
files once, in isolation, and prints them under `FLAKY:`. A second failure
aborts. `FLAKE_RETRY=0` disables the retry.

### Fast path: `--skip` / `SKIP_LOCAL_CHECKS=1`

`scripts/release.sh production --skip` (or `SKIP_LOCAL_CHECKS=1`) skips the
release-gate steps — the pristine clone and `pub get --enforce-lockfile`,
format, analyze, test, compile, and `pub publish --dry-run` — and prints each
where it would run plus a summary. The production preflight (clean tree, unused
tag, release commit on the default branch) and every publish / tag / push-tag /
GitHub release / post-publish verify step still run, so the release still ships
and verifies. It is intended for the development line: a release without
`--skip` runs the full gate exactly as today, and CI grades every commit either
way. `--help` lists the flag.

### Production, after a green gate

| step | what lands | idempotency |
|---|---|---|
| `publish` | `dart pub publish --force` from the pristine gate tree | skipped when the registry already lists the version |
| `tag` | annotated tag `vX.Y.Z` on the release commit | skipped when the tag exists |
| `push-tag` | `git push origin refs/tags/vX.Y.Z` | skipped when the remote has it |
| `release` | `gh release create` with the CHANGELOG section as notes | skipped when the release exists |
| `verify` | `dart pub cache add zuraffa_mutation_test --version X.Y.Z` resolves from pub.dev | always runs |

Each step prints `MILESTONE: <step> — <status>`. A production publish must be
preceded by a green rehearsal (`development` or `staging`) unless the
operator decides otherwise.

Resume: pub versions are immutable. If a run dies after the upload, the next
run sees the version on the registry and finishes only the missing tag /
release / verify steps. Never "fix" a refused upload by bumping a version.

## Credentials

- pub.dev uses OAuth2, not a bearer token. The script needs
  `~/Library/Application Support/dart/pub-credentials.json` (macOS) or
  `$XDG_CONFIG_HOME/dart/pub-credentials.json` (Linux) with publish rights
  for the account that owns the package name. The forklift brief installs
  the pool's `DART_PUB_TOKEN` there; on a workstation run `dart pub login`.
  Never `dart pub token add https://pub.dev`.
- Tags and the GitHub release need `gh auth login` as a user with push
  rights on `arrrrny/zuraffa_mutation_test`.

## Replacing `mutation_test` in a consumer package

Both executable names are provided (`mutation_test` and
`zuraffa_mutation_test`), so CLI invocations (`dart run mutation_test`,
`mutation_test <config.xml>`, XML configs and report formats) stay as they
are. Only the dependency changes:

```bash
dart pub remove mutation_test
dart pub add --dev zuraffa_mutation_test
# imports, if the library API is used:
#   package:mutation_test/...  →  package:zuraffa_mutation_test/...
```

## Local execution migration

The safe-local-scope change is a behavioral breaking change released in 2.0.1 by explicit operator decision. Existing CLI and `MutationTest` constructor forms remain source-compatible, but an unattended local full run now fails before mutation or test execution.

- Automation: add `--changed-since <git-ref>` to each invocation.
- Deliberate maintainer full run: add `--allow-local-full` to that invocation only.
- Direct API full run: construct `MutationTest(..., allowLocalFull: true)`.
- Direct API changed scope: construct `MutationTest(..., changedSince: '<git-ref>')`.
- GitHub Actions: no local option is required; full and sharded hosted runs are unchanged. It is the only CI provider auto-exempted; other providers need `--changed-since <ref>` or `--allow-local-full`.

Repository configuration and persisted state cannot grant local-full consent.
