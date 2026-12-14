# Milestone 0.1 implementation backlog

Milestone 0.1 remains open. Each task is tracked in a GitHub issue. Dependencies below use stable task IDs. Scope implements parts of FR-001/002/012/017/018 and NFR-002/003/004/005/006/007. Extraction, search and full editor behavior remain 0.2.

## M01-01 — Verify Xcode and establish native app shell

Tracking: [issue #1](https://github.com/highoncodeine/specs/issues/1).

Requirements: FR-018, NFR-005, NFR-006, NFR-007. Dependencies: full Xcode installation and first launch.

Create one macOS app, one local SpecsCore package, a shared specs scheme, and meaningful test targets. Use Swift 6, macOS 15+ and Apple Silicon as the initial baseline. Keep core free of AppKit/SwiftUI and avoid empty modules or fake product controls.

Acceptance:
- Record the Xcode, SDK, host OS, and deployment target in BOOTSTRAP.md. Verify an unsigned arm64 Debug build and reuse applicable passing evidence.
- Show that the native NavigationSplitView and Settings launch, the empty Library explains its state, and appearance selection works. Existing functional evidence may be used.
- Shared scheme and package resolution are tracked; no user state or signing identity is committed.
- Verify a meaningful core invariant and pass the required repository CI checks.

The owner approved deferring further UI automation, audits, VoiceOver, keyboard-only picker, typography, and macOS 15 runtime verification on 2026-12-14. [Issue #11](https://github.com/highoncodeine/specs/issues/11) tracks the remaining M01-08 and 0.5 review work. NFR-005 remains open.

## M01-02 — Decide storage through migration and recovery spike

Tracking: [issue #2](https://github.com/highoncodeine/specs/issues/2).

Requirements: NFR-002, NFR-004, NFR-006, FR-017. Dependencies: M01-01.

Evaluate SQLite/GRDB against native alternatives using temporary synthetic data. Choose the smallest approach that supports FTS5, explicit migrations and crash recovery. Do not add a dependency until its license and maintenance are reviewed.

Acceptance:
- ADR records alternatives, dependency/license review, measured spike results and selected storage implementation.
- Demonstrate transaction rollback, schema migration, reopen, unsupported future-schema rejection and recovery from interrupted writes.
- Document DB/original-file reconciliation states and safe directory layout; tests never touch real user data.
- A material departure from the product baseline requires owner approval; implementation of persistent features depends on the accepted ADR.

## M01-03 — Implement persistent folder operations

Tracking: [issue #3](https://github.com/highoncodeine/specs/issues/3).

Requirements: FR-001, NFR-004, NFR-005. Dependencies: M01-01, M01-02.

Implement native folder creation, rename, move and deletion over the chosen repository abstraction.

Acceptance:
- Folder CRUD and stable ordering survive relaunch; empty/invalid names receive actionable feedback.
- Reject self-parenting, cycles and missing parents with deterministic tests.
- Define and test the nonempty-folder deletion policy, confirmation and recovery; never silently destroy source/reviewer content.
- Storage failures leave UI/data consistent; keyboard, undo/recovery and VoiceOver paths are checked.

## M01-04 — Implement bounded managed import service

Tracking: [issue #4](https://github.com/highoncodeine/specs/issues/4).

Requirements: FR-002, FR-012, FR-017, NFR-002, NFR-003, NFR-004. Dependencies: M01-02.

Accept PDF/PPTX/DOCX/TXT/MD as managed originals. This task validates containers and file safety; extraction is deferred. Define configurable byte/archive limits with synthetic boundary cases before parsing.

Acceptance:
- Sanitize paths, use UUID storage, preserve original metadata and stream copying/hash work off the UI actor.
- Reject unsupported types, malformed containers, oversized input, path traversal, symlinks and archive expansion abuse without executing content or network access.
- Stage, validate and atomically promote originals with transactional metadata; inject failures before/after promotion and reconcile orphaned files on restart.
- Deterministic duplicate policy asks whether to reuse or import again; cancellation removes temporary data and leaves no ready record pointing at a missing original.
- Removing the external source after success does not affect the managed copy.

## M01-05 — Connect native import UI and processing states

Tracking: [issue #5](https://github.com/highoncodeine/specs/issues/5).

Requirements: FR-002, FR-012, FR-018, NFR-003, NFR-005. Dependencies: M01-03, M01-04.

Connect picker and drag/drop to the same import service with sandbox-compatible scoped access. UI must distinguish imported from extracted/ready-for-generation.

Acceptance:
- Picker/drop produce equivalent results; import into selected folder persists after relaunch.
- Progress, cancel, duplicate prompt, failed import and retry work without blocking typing/navigation.
- Scope access ends on success, failure and cancellation; no extra broad filesystem entitlement.
- Missing permission, disk failure and partial batch success have actionable UI states; retry never duplicates successful items silently.
- Native keyboard/VoiceOver and no-network manual checks use synthetic files.

## M01-06 — Validate TextKit block editing feasibility

Tracking: [issue #6](https://github.com/highoncodeine/specs/issues/6).

Requirements: FR-008, FR-009, NFR-005, NFR-006. Dependencies: M01-01.

Build a bounded engineering spike, not the shipping editor. Compare native TextKit bridging and SwiftUI text editing against the required block interactions.

Acceptance:
- Record cross-block selection, input methods, undo/redo, keyboard navigation, accessibility and long-document responsiveness using a synthetic fixture.
- Demonstrate stable block IDs and serialization roundtrip without making renderer state the persisted schema.
- ADR selects an approach, lists unsupported interactions and follow-up 0.2 work; remove discarded prototypes and unused dependencies.
- No full reviewer, slash menu or AI integration is claimed complete from this spike.

## M01-07 — Validate extraction and preview feasibility

Tracking: [issue #7](https://github.com/highoncodeine/specs/issues/7).

Requirements: FR-003, FR-004, FR-009, NFR-002, NFR-003. Dependencies: M01-01.

Spike PDFKit, bounded Open XML and plain text extraction with source locators; test Quick Look availability and slide/page navigation. No full search index or parser pipeline yet.

Acceptance:
- Synthetic samples cover PDF/PPTX/DOCX/TXT/MD, corrupt ZIP, image-only PDF, Unicode and oversized input.
- Record stable locator strategy, cancellation behavior, parser limits and unsupported math/images; disable external XML entities and external relationship fetching.
- Exact PPTX slide navigation is demonstrated or a documented whole-document fallback is selected.
- ADR documents parser/dependency choices, licenses and remaining 0.2 work; no private course content is used.

## M01-08 — Activate macOS CI and verify the 0.1 acceptance gate

Tracking: [issue #8](https://github.com/highoncodeine/specs/issues/8).

Requirements: NFR-003, NFR-004, NFR-005, NFR-007. Dependencies: M01-01 through M01-07.

Activate the existing macOS workflow only after the shared scheme and tests work locally. Pin the chosen Xcode selection on a supported hosted runner and fail if unavailable; do not silently use a different toolchain.

Acceptance:
- Clean checkout resolves dependencies and passes unsigned build, domain/storage/import tests and app launch tests locally and in Actions.
- Failure, cancellation and restart/recovery evidence is recorded; CI needs no model credentials, signing secrets or private fixtures.
- Add the observed macOS check name to main protection; repository/title checks remain required.
- Record results and known gaps in changelog/roadmap; mark 0.1 complete only when every exit gate passes, including documented spikes and native manual checks.
- Review the isolated UI audit and native keyboard, VoiceOver, and contrast evidence for the shell. Track typography and macOS 15 runtime evidence through the 0.5 review in [issue #11](https://github.com/highoncodeine/specs/issues/11).
- Release workflow remains inactive and no installer is published.
