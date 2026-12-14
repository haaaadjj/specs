# Library and imports

Requirements: FR-001 FR-002 FR-003 FR-004 NFR-002 NFR-003

## Scope
Create nested folders, native import and status; keep originals; digital extraction/preview/search follow in 0.2.

## Acceptance criteria

Folder persistence, managed-copy safety, duplicates and import cancellation are 0.1 gates. Extraction-dependent corruption checks, search and previews are 0.2 gates. Container/type/size safety is required already at import; imported does not imply extracted. See [0.1 tasks](../MILESTONE_0_1.md).
- Folder rename/move persists after relaunch.
- cycle rejected.
- drag/drop and picker yield same result.
- deleting original external file does not break managed copy.
- unsupported/corrupt file shows error.
- duplicates explicit.
- cancel cleans temporary files.
- search locates known synthetic text.
- unsupported preview falls back with warning.

## Verification
Add unit/integration tests for logic and failure paths, and manual native UI checks where applicable. Use synthetic fixtures only. Record limitations in PR.

## Folder operations (M01-03)

The Library is the root destination. Create folders from the toolbar or with Shift-Command-N. Use the folder's context menu or the detail toolbar to create subfolders, rename, move, or request deletion. Names are trimmed and must contain 1–120 characters with no slashes or control characters. Ordering is stable across rename, move, and reopen.

Deletion requires confirmation. The repository rejects folders containing subfolders. Undo Delete restores the newest deleted folder with its UUID, parent, and order while the Library window remains open. Storage errors are shown without applying uncommitted changes to the displayed library.
