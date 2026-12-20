# Chore Implementation: Publish zuraffa_mutation_test 2.0.1

- **Slug**: release-2-0-1
- **Implemented**: 2026-12-20T16:25:00Z
- **Assessment**: ./assessment.md
- **Status**: applied
- **Branch**: `chore/release-2.0.1`

## Summary

Prepared 2.0.1 from merged master `e0c0217`, packaging the explicit local-scope behavior already merged in PR #43. The operator explicitly selected the patch version to accelerate fleet dependency migration; issue #44 records that decision.

## Changes

| File | Change | Notes |
|------|--------|-------|
| `pubspec.yaml` | modified | Package version 2.0.1. |
| `lib/src/version.dart` | modified | Runtime version 2.0.1, pinned by `test/version_test.dart`. |
| `CHANGELOG.md` | modified | Moved the two Unreleased scope-guard entries into 2.0.1 and retained the explicit breaking-behavior warning. |
| `README.md` | modified | Added the 2.0.1 explicit-scope migration summary. |
| `PUBLISH.md` | modified | Records the operator-selected 2.0.1 version decision. |
| `lib/src/oss_licenses.dart` | regenerated | Refreshed with the project-resolved `dart_pubspec_licenses` generator against the current pubspec and lockfile. |
| `.specify/chores/release-2-0-1/` | added | Issue, assessment, implementation and PR evidence. |

## Verification

- `dart pub get` — resolved successfully; committed lockfile did not change.
- `dart test -j 2 test/version_test.dart test/license_report_test.dart` — 2/2 passed on the final generated tree (`/tmp/zmt-201-focused-final.log`).
- `dart format --output=none --set-exit-if-changed .` — 120 files, 0 changed after regeneration.
- `dart analyze` — No issues found after regeneration.
- Generated self-entry inspection — `zuraffa_mutation_test 2.0.1` and `version: '2.0.1'` present.
- `git diff --check` — generator output initially had one extra blank line at EOF; removed exactly that final newline and reran successfully.

## Deviations from Assessment

- Regeneration produces a substantial diff because the committed historical license file was already stale against the current pubspec/lockfile and had different formatting/dependency contents. Both generator 3.0.15 and the project-resolved 3.2.0 showed the same substantive dependency drift. The full generator output is retained rather than hand-editing generated code; reviewers can inspect the complete diff.
- The generator requires `FLUTTER_ROOT` on this host even for this Dart package. It was invoked with the installed Flutter SDK path and `PUB_CACHE` explicitly set; this did not change package dependencies.
- The generator adds one blank line beyond the final newline at EOF. Exactly that extra byte was removed to satisfy `git diff --check`; no generated content was otherwise edited.
- The complete suite and pristine release gate are not claimed as locally passed yet. They remain for pool/hosted validation and the post-merge `scripts/release.sh staging` / `production` flow.
- No full local mutation sweep was run and nothing has been published.

## Follow-ups

- Open the release PR closing #44 and let the pool complete review and merge.
- After merge, publish from fresh merged master on this machine and verify pub.dev, `v2.0.1`, and the GitHub release.
- Consider a separate chore to make license regeneration reproducible in CI; do not expand this release into that tooling change.
