## Summary

Prepare **`zuraffa_mutation_test` 2.0.1** from merged master `e0c0217`, packaging the explicit local-scope behavior already reviewed and merged in PR #43.

The operator explicitly selected 2.0.1 to accelerate the fleet dependency migration. This release adds no runtime behavior beyond PR #43.

- `pubspec.yaml` and `lib/src/version.dart` report 2.0.1.
- The two Unreleased changelog entries move into 2.0.1, retaining the explicit breaking-behavior warning.
- README/PUBLISH document `--changed-since <ref>` for automation and `--allow-local-full` for one deliberate maintainer run.
- `lib/src/oss_licenses.dart` is refreshed with the project-resolved `dart_pubspec_licenses` generator against the current pubspec/lockfile.

Closes #44

## Versioning note

PR #43 originally recommended a new major version because unattended local full runs now refuse by default. The operator explicitly overrode that recommendation for this release. The behavior and required migration remain prominently documented; this PR does not disguise the change as behavior-neutral.

## Generated-file note

The committed historical license file was already stale against the current dependency graph and formatting. Regeneration therefore produces a substantial diff, including currently resolved direct/transitive dependencies. Generator 3.0.15 and project-resolved 3.2.0 showed the same substantive drift. The full generator output is retained instead of hand-editing generated code. Its one extra blank line at EOF was removed solely to satisfy `git diff --check`.

## Verification

- `dart pub get` — resolved; committed lockfile unchanged.
- `dart test -j 2 test/version_test.dart test/license_report_test.dart` — **2/2 passed** on the final tree (`/tmp/zmt-201-focused-final.log`).
- `dart analyze` — **No issues found** (`/tmp/zmt-201-analyze-final.log`).
- `dart format --output=none --set-exit-if-changed .` — **120 files, 0 changed** (`/tmp/zmt-201-format-final.log`).
- `git diff --check` — passed after removing only the generator's extra EOF blank line.
- Generated self-entry inspected: `zuraffa_mutation_test 2.0.1`, `version: '2.0.1'`.
- Publish dry-run will be rerun from the clean committed tree; its earlier stop was solely the expected uncommitted-files warning.

## Verification limits

- The complete suite and pristine release gate are not claimed as passed locally. Pool/hosted CI owns final certification; after merge, `scripts/release.sh staging` and `production` run the clean-checkout gate before publication.
- No full local mutation sweep was run. Full local mutation remains explicit opt-in.
- Nothing has been published by this PR.

## Process lines

- `skill sync: n/a` — release metadata and generated license metadata only; no exported agent-skill behavior changes.
- `test-after waiver: release-only version/documentation/generated metadata; no new runtime behavior. Version and license tests plus formatting/analyze validate the edited surfaces.`
