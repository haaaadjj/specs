# Roadmap and gates

| Milestone | Scope | Exit gate |
|---|---|---|
| 0.0 | Specifications, repository checks, GitHub setup | Owner reviews license, settings, ADRs; hygiene CI passes. |
| 0.1 | App shell, storage, folders, import foundation, editor/extraction spikes | App builds, persistent folder CRUD, managed import, tested error path, CI build activated; spikes documented. |
| 0.2 | Digital document extraction/search/preview; editor; standard reviewer generation | Mixed synthetic lectures -> editable grounded reviewer offline, autosave and recoverable edits. |
| 0.3 | Cloud/local AI adapters and validation; optional on-device | Mock and manual provider tests, explicit consent, cancellation, schema/grounding evaluation. |
| 0.4 | Flashcards and study | Manual/generated decks, offline review and persistent scheduling. |
| 0.5 | Exports, local backup, distribution, accessibility | Export roundtrip, restore test, release readiness, scalable typography, and macOS 15 runtime verification. |
| 1.0 | Stable release | All FR/NFR gates met, manual student feedback, migrations, documented signed distribution. |

Milestone 0.0 is **complete**. Owner approval and exit criteria were verified 2026-12-10. Milestone 0.1 acceptance uses functional implementation, compilation, and deterministic tests. The native shell and its deferred verification are tracked in the [M01-01 verification record](M01_01_VERIFICATION.md). [Milestone 0.0 closure record](INITIALIZATION.md#milestone-00-closure--2026-12-10)

Implementation breakdown: [Milestone 0.1 tasks and acceptance criteria](MILESTONE_0_1.md). No application milestone is complete at bootstrap.

M01-01 through M01-07 have merged. M01-08 records the final compilation and deterministic test gate. Exhaustive UI and accessibility verification is tracked for Milestone 0.5 in Issue #11. [M01-08 verification](M01_08_VERIFICATION.md)

First vertical slice (spans 0.1–0.2): synthetic PDF -> folder -> extract -> standard reviewer -> edit -> reopen. Do not wait for AI to test product value. Later: practice exams, expanded OCR/diagrams/math, PDF toolkit, analytics, iOS and optional paid add-ons. No in-app GitHub integration or workspace sharing planned.
