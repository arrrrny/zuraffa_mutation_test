# RED Plan — Explicit Local Full Opt-In

Initial RED contracts were recorded before implementation. Actual commands and outputs are in `cycle-log.md`; this table remains the behavior index.

| ID | Behavior | RED assertion | Required proof |
| --- | --- | --- | --- |
| BE-01 | Default local full refusal | An ordinary local full-scope invocation exits 2 and names the explicit full-run option | Exit/output plus unchanged source and a spawned-command marker that remains absent |
| BE-02 | Explicit local full allowance | The same invocation with the per-run full option reaches the fixture runner | Runner marker exists; this test uses a harmless stub, never a real full suite |
| BE-03 | Explicit changed scope | A verifiably selected subset runs without the full option | Only selected files reach the runner; a full-inventory file with a changed-looking name is not enough |
| BE-04 | Hosted full behavior | A hosted full-scope fixture reaches the runner without the local option | Runner marker exists |
| BE-05 | Non-mutating operations | Help, version, dry census, and report-only grading keep their established local behavior | Exit/output regression fixtures |
| BE-06 | Shared-gate enforcement | A delegated local full request cannot bypass the engine default or fabricate consent | No runner marker; explicit delegated consent is required |

Record each actual RED command and output in `tdd/cycle-log.md` before implementing the corresponding behavior. Do not run a real full local mutation suite to produce RED evidence; use a harmless fixture runner.
