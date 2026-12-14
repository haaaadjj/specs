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

## Managed import service (M01-04)

The background actor streams a security-scoped original into private staging and computes SHA-256. Import accepts digital or image-only PDFs, DOCX, PPTX, and UTF-8 TXT and Markdown. It rejects encrypted PDFs, unsafe ZIP entries, malformed containers, and empty or missing required Office package parts. The service validates containers without extracting study text.

Default limits are 64 MiB per input, 4 MiB for plain text, 1,024 Office archive entries, 16 MiB per expanded entry, 128 MiB expanded in total, and a 200:1 per-entry expansion ratio. Office packages use the single-volume, non-ZIP64 format. The service checks the central directory, streams every entry, verifies its declared length and CRC, and bounds XML depth. Paths stay inside the archive reader and external XML entities are disabled.

An import with a matching hash returns the oldest available match. Reuse selects that exact managed copy, or the caller can import a separate copy. Committed metadata records the source name, destination, hash, type, byte count and time. An imported record represents a readable managed copy and carries no extraction claim.

A failed or cancelled import commits no ready source row. On reopen the service quarantines orphaned copies, preserves records for missing originals, and reports the recovery counts. SQLite foreign keys protect destinations with managed sources.

## Folder operations (M01-03)

The Library is the root destination. Create folders from the toolbar or with Shift-Command-N. Use the folder's context menu or the detail toolbar to create subfolders, rename, move, or request deletion. Names are trimmed and must contain 1–120 characters with no slashes or control characters. Ordering is stable across rename, move, and reopen.

Deletion requires confirmation. The repository rejects folders containing subfolders or managed sources. Undo Delete restores the newest deleted folder with its UUID, parent, and order while the Library window remains open. Storage errors are shown without applying uncommitted changes to the displayed library.

## Native import (M01-05)

Select a folder and choose Import Files with Command-I, or drop files into that folder's detail area. Both inputs use the same queue and destination capture. The queue shows per-file progress and outcomes. Cancel stops pending work while preserving completed imports. Retry affects only the selected failed or cancelled job and checks for duplicates again. Reuse keeps the existing copy in its current folder. Choose Import Again to create a separate managed copy in the selected folder.

The sandbox grants read-only access to user-selected files. The service ends any security scope when copying stops. Folder contents show Imported separately from extraction, and unavailable originals are reported. No network entitlement is needed.
