# Roadmap and gates

| Milestone | Scope | Exit gate |
|---|---|---|
| 0.0 | Specifications, repository checks, GitHub setup | Owner reviews license, settings, ADRs; hygiene CI passes. |
| 0.1 | App shell, storage, folders, import foundation, editor/extraction spikes | App builds, persistent folder CRUD, managed import, tested error path, CI build activated; spikes documented. |
| 0.2 | Digital document extraction/search/preview; editor; standard reviewer generation | Mixed synthetic lectures -> editable grounded reviewer offline, autosave and recoverable edits. |
| 0.3 | Cloud/local AI adapters and validation; optional on-device | Mock and manual provider tests, explicit consent, cancellation, schema/grounding evaluation. |
| 0.4 | Flashcards and study | Manual/generated decks, offline review and persistent scheduling. |
| 0.5 | Exports, local backup, distribution, accessibility | Export roundtrip, restore, and pre-release refinement covering comprehensive regression, accessibility, typography, performance, and supported macOS runtimes. |
| 1.0 | Stable release | All FR/NFR gates met, manual student feedback, migrations, documented signed distribution. |

Milestone 0.0 is **complete**. Owner approval and exit criteria were verified 2026-12-10. Milestone 0.1 acceptance uses functional implementation, compilation, and deterministic tests. The native shell and its deferred verification are tracked in the [M01-01 verification record](M01_01_VERIFICATION.md). [Milestone 0.0 closure record](INITIALIZATION.md#milestone-00-closure--2026-12-10)

Implementation breakdown: [Milestone 0.1 tasks and acceptance criteria](MILESTONE_0_1.md).

Milestone 0.1 is **complete**. M01-08 passed the compilation and deterministic test gate. Exhaustive UI and accessibility verification is tracked for Milestone 0.5 in Issue #11. [M01-08 verification](M01_08_VERIFICATION.md)

First vertical slice (spans 0.1–0.2): synthetic PDF -> folder -> extract -> standard reviewer -> edit -> reopen. Do not wait for AI to test product value. Later: practice exams, expanded OCR/diagrams/math, PDF toolkit, analytics, iOS and optional paid add-ons. No in-app GitHub integration or workspace sharing planned.

### Milestone 0.2 workflow

Open a folder to process its managed sources. Search text or preview a locator there. Choose **Create Reviewer** to select folder contents, documents or inclusive ranges. Standard runs offline. It groups normalized passages by heading or subject and ranks topics, then selects one third, two thirds or all for focused, balanced or comprehensive coverage. Detail selects up to one, two or four sentences per passage. Labels and prompts support English and Filipino. Excerpts stay in their original language. Topic coverage is a heuristic, not an accuracy score.

Save the preview as an editable draft. Use slash insertion, Cite, and the block controls to edit. History retains the last 20 saved revisions. Regeneration compares a section with a fresh extraction from its saved selection before explicit replacement. The original coverage report describes generation only.

The synthetic science fixture checks selected passages, exclusions, PDF and text locators, ordered sections, breadth, detail and saved edits against the accuracy, coverage, grounding and organization criteria. Clarity and usefulness still need student feedback. No numeric quality score is claimed. Scanned pages, equations, diagrams and exact slide jumps remain outside digital extraction. Pre-release verification remains tracked in Issue #11.
