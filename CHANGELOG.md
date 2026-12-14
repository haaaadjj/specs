# Changelog

All notable changes will be recorded here. Use Semantic Versioning; pre-1.0 versions may introduce incompatible changes with documented migrations.

## [Unreleased]

### Added
- Native file picker and Finder drop for the selected folder, with import progress, cancellation, duplicate choices, and per-file retry.
- Bounded managed import with explicit duplicate choices, atomic original promotion, and storage recovery.
- Native persistent folder creation, rename, move, and confirmed empty-folder deletion with in-session recovery.
- M01-01 native SwiftUI library shell and Settings, local platform-neutral SpecsCore package, shared Xcode scheme and deterministic core/UI tests.
- Public repository, protected PR workflow, security features, milestones and linked implementation board.
- Initial product specifications, engineering guidelines and repository automation templates.

### Fixed
- Labeled the native Library and Settings window content groups for assistive navigation.
- Used the native menu picker style and the default system text color in appearance Settings.

### Changed
- Scoped pinned macOS CI to compilation and deterministic tests. Tracked the unresolved UI and accessibility findings for pre-release refinement.
- Selected PDFKit and bounded Open XML parsing for extraction, with a whole-document fallback for PPTX previews.
- Selected a continuous TextKit 2 surface for the future macOS reviewer after testing selection, input composition, undo, and stable model IDs.
- Selected system SQLite for the local library after a synthetic migration and interrupted-write recovery spike.
- Adopted implementation-first validation and moved the remaining shell accessibility and macOS 15 runtime checks to milestone and release reviews.
- Recorded owner approval and verified closure of Milestone 0.0; later implementation gates remain in place.
- Switched title validation to permission-free pull_request events after hosted policy rejected pull_request_target.
- Finalized owner-approved MIT licensing with highoncodeine as copyright holder.
- Hardened tracked-file validation, commit/title checks, action pins and ignore rules.
- Defined dependency-ordered 0.1 tasks, architecture evidence gates and release procedures.

No application functionality has been released.
