# Feature Specification: Explicit Local Full Opt-In

**Feature Branch**: `feat/issue-42`

**Created**: 2026-12-20

**Status**: Implementation verification

**Input**: Make full local verification opt-in rather than the default. Routine local mutation uses an explicit verifiable changed-scope slice. A maintainer may deliberately run full local mutation; automation, merge, release, and default CI commands must never enable it implicitly. Help, version, dry census and report-only operations remain local. The shared gate must not bypass the guard. Hosted full-scope behavior remains unchanged.

## User Scenarios & Testing

### User Story 1 - Safe defaults prevent accidental expensive local runs (Priority: P1)

A contributor or automation agent runs a normal local verification command. The system performs only the explicitly selected changed scope and does not silently expand it into a full-suite, full-coverage, or full-mutation run.

**Why this priority**: Accidental full runs can occupy a shared worker for hours and starve every other task. Safe defaults protect the fleet without removing a maintainer's ability to investigate locally.

**Independent Test**: Start with a fixture containing two scoped source files, select only one changed file, and invoke ordinary local verification. Only the selected file is eligible for mutation and no unselected test command starts.

**Acceptance Scenarios**:

1. **Given** an ordinary local invocation with no full-run option, **When** the requested scope is broader than the explicitly selected changed scope, **Then** the run is refused before source mutation or test execution and the refusal explains how to proceed.
2. **Given** an explicitly selected changed scope, **When** local verification runs, **Then** only that scope is processed and the evidence identifies the selected files.
3. **Given** repository configuration or persisted state that did not come from the current invocation, **When** an automation command runs, **Then** it cannot enable a full local run implicitly.

### User Story 2 - A maintainer can deliberately run full local verification (Priority: P1)

A maintainer explicitly requests a full local run for a single invocation when investigating a defect or certifying a change away from hosted CI.

**Why this priority**: The safety rule must not remove a legitimate debugging and verification capability.

**Independent Test**: Invoke the same full-scope fixture with the explicit per-run full option and verify that the run proceeds; invoke it without that option and verify that it is refused before any test process starts.

**Acceptance Scenarios**:

1. **Given** a full-scope request with the explicit per-run full option, **When** a maintainer executes it locally, **Then** the full requested scope may run.
2. **Given** the same request without the option, **When** it executes locally, **Then** it fails before mutation or test execution.
3. **Given** a hosted CI invocation, **When** full certification runs, **Then** existing hosted behavior is preserved and the local-only option is not required.

### User Story 3 - Non-mutating local operations remain available (Priority: P2)

A contributor needs help, version information, a dry mutant census, or grading of an existing report without launching a mutation run.

**Why this priority**: These operations are cheap and useful locally; refusing them would make the safety control obstructive without reducing expensive work.

**Independent Test**: Run each non-mutating operation locally with no full-run option and verify its established result.

**Acceptance Scenarios**:

1. **Given** help or version requested locally, **When** no full-run option is present, **Then** the operation succeeds normally.
2. **Given** a dry census or report-only grading requested locally, **When** no test execution is required, **Then** the operation retains its existing behavior.

### Edge Cases

- A scope manifest happens to be named `changed-scope.xml` but contains the full inventory: naming alone must not establish changed-scope intent.
- An explicit changed selection is empty because no relevant source changed: the run reports a legitimate no-op rather than expanding to full scope.
- A shared gate delegates to the engine: it cannot bypass the same default or manufacture the maintainer's explicit full-run consent.
- Hosted CI sets its environment: local full-run restrictions do not change established hosted full certification.
- A refused invocation leaves source bytes untouched and spawns no test command.

## Requirements

### Functional Requirements

- **FR-001**: Ordinary local automation MUST default to an explicitly selected changed scope and MUST NOT silently expand it to full verification.
- **FR-002**: A local full-scope mutation request without explicit per-invocation consent MUST be refused before source mutation or test-command execution.
- **FR-003**: A maintainer MUST be able to permit one deliberate local full run explicitly; that consent MUST NOT be read from repository configuration, persisted state, or an automation default.
- **FR-004**: Changed-scope eligibility MUST be established by explicit selection or verifiable scope evidence, not by a filename convention alone.
- **FR-005**: Help, version, dry census, and report-only grading MUST retain their local behavior when they do not execute mutation tests.
- **FR-006**: Hosted CI full-scope and sharded certification MUST retain its existing behavior.
- **FR-007**: Every local entrypoint, including a shared gate that delegates to the engine, MUST enforce the same default and explicit-consent rule.
- **FR-008**: A refusal MUST leave source bytes unchanged and MUST spawn no test command.
- **FR-009**: Documentation and migration examples MUST distinguish default changed-scope automation from an explicitly requested local full run.

## Success Criteria

### Measurable Outcomes

- **SC-001**: In contract fixtures, 100% of unapproved local full-run attempts are refused before mutation and before any test process starts.
- **SC-002**: 100% of explicitly approved local full-run fixtures and hosted full-run fixtures retain their intended execution path.
- **SC-003**: Changed-scope fixtures process only the selected files; zero unselected files are mutated.
- **SC-004**: Help, version, dry census, and report-only fixtures retain their prior exit behavior in 100% of regression cases.
- **SC-005**: Every behavioral requirement has RED evidence recorded before its implementation and GREEN evidence afterward.

## Assumptions

- The explicit full-run control applies to one invocation and is not persisted as fleet or repository policy.
- Full local tests and coverage follow the same operator-directed policy at the fleet gate layer; this package's executable change owns mutation enforcement.
- Existing hosted workflows are the routine owners of full-fleet certification, supplemented by daily latest-HEAD full-mutation certification.
- A dry census is non-mutating even though it reads the complete requested inventory.
