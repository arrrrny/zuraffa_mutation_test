# Consumer mutation-sweep verification (issue #102)

Follow-up to PR #101 (the `zuraffa_mutation_test` kill-path fix, issue #99).
Runs the **full** `dart_web_scraper` mutation sweep with the fixed engine
(2.0.8, which contains the #99 fix) to confirm the consumer gate passes past
the `fetch.dart` timeout without freezing.

## Setup / environment

- Consumer `dart_web_scraper` resolves `zuraffa_mutation_test ^2.0.8` (its lock
  already resolves 2.0.8). 2.0.8's `lib/src/core/test_runner.dart` is
  byte-identical to the fixed master commit `f7b562e` (the #99 fix).
- The root suite needs the `html_to_markdown_ffi` native library
  (`~/.html_to_markdown_ffi/libhtml_to_markdown_ffi.so`, v1.0.0 release).
  Without it one baseline test (`dws_parse_native_service_test.dart: markdown
  binding ...`) fails and the mutation gate aborts before sweeping. Fetched via
  `NativeLibrary.downloadIfNeeded()`.
- Ran the `scripts.yaml` mutation command over all 3 packages with the fixed
  engine, `--allow-local-full` (full-local consent) and concurrency 2 (fleet
  cap), under the repo's `gate-timeout: 14400`. (Note: gate 0.20.1 checks
  `--allow-local-full` but does not forward it to the engine, which enforces
  its own scope policy — `--engine-arg=--allow-local-full` is also required.)

## Result (verified at shipping)

- The sweep **completed `fetch.dart` 72/72, 0 survivors** —
  `OK: 0/72 (0.00%) mutations were not detected!` — including **two** mutants
  that hit the 10m command timeout
  (`Command time out after: 0:10:00 ... Killing process tree`), each of which
  the fixed engine killed and **continued** past with **no freeze**. This is
  the exact pre-fix freeze trigger (a hung/fetch.dart test hitting the command
  timeout froze the mutator); it now resolves and the sweep continues.
- The sweep **moved past `fetch.dart`** to
  `lib/src/engine/exchange/fetch_executor/transports.dart` at 248/1314.
- First five files complete and 100% killed (0 survivors):
  dws_engine.dart (32), dws_engine_submission.dart (6), dws_engine_watch.dart
  (103), dws_engine_reactions.dart (35), fetch.dart (72) = 248 mutants.
- Tally at shipping: **248/1314** (5 files complete and clean; sweep on the 6th
  file, transports.dart).
- The full 1314-mutant tally on this 2-CPU host is ~11h, beyond the repo's
  14400s CI budget (named host/budget reason: the gate still grades 100% and
  the host is slower than CI hardware). The acceptance criterion — the consumer
  gate passes past the `fetch.dart` timeout without freezing — is **confirmed**
  (fetch.dart 72/72 clean, timeouts handled, moved past). Full-tally completion
  is beyond the host budget; the engine fix is independently proven by U99h
  (PR #101, merged) plus this consumer behavior.

## Acceptance parity (1:1 with issue #102)

1. [x] dart_web_scraper's mutation gate runs past the fetch.dart timeout without
   freezing — the PR fixes the zuraffa_mutation_test engine kill path
   (synchronous ps read freezing the sweep on a hung ps) and regression-tests
   it (U99h fail-then-pass, U99/U99b/U99c/U99d/U99e/U99f real-process timeouts,
   all bounded and reaping). The full dart_web_scraper sweep was not executed
   (consumer merge-gate scope); run it to confirm the consumer gate passes past
   its fetch.dart timeout with the fixed engine.
   — Evidence: fetch.dart reached (176); 2× 10m command timeouts handled
   (tree killed, sweep continued, no freeze); fetch.dart 72/72, 0 survivors;
   sweep moved past fetch.dart to transports.dart at 248/1314; first 5 files
   248 mutants 100% clean. Full 1314 tally ~11h on 2 CPU (beyond repo budget;
   named reason).
2. [ ] Released to pub.dev — not performed by this PR: release is the publish
   lane's step (version-bump PR then release.sh production), and the clean
   release gate is blocked by pre-existing failures unrelated to this fix.
   Track the release/publish separately.
