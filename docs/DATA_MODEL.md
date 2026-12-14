# Data model (logical, not final SQL)

Use UUID identifiers, explicit schema version, foreign keys and transaction boundaries; timestamps UTC, stable ordering independent of title. Define exact migrations at implementation.

[ADR 0004](adr/0004-library-storage.md) records the selected SQLite adapter, directory layout, migration rules, and reconciliation states.

| Entity | Fields / relationships |
|---|---|
| Folder | id, parentID?, name, sortOrder, timestamps |
| SourceDocument | id, folderID, originalName, mediaType, contentHash, relativePath, extractionState, warnings, timestamps |
| SourceSegment | id, sourceID, extractionRevision, locator (page/slide/section), order, text, heading, warnings |
| Reviewer | id, folderID, title, templateSnapshot, generationSettings, revision, timestamps |
| Block | id, reviewerID, order, type, versioned payload, origin (manual/extracted/AI/supplemental), provenance |
| SourceReference | id, blockID or cardID (exactly one), sourceID, segmentID, locator snapshot, excerpt, status |
| ReviewerTemplate | id, name, ordered sections, coverage/detail defaults, schemaVersion |
| FlashcardDeck | id, folderID, title, timestamps |
| Flashcard | id, deckID, front, back, order, dueDate, scheduleState |
| StudyEvent | id, cardID, ratedAt, rating, prior/new scheduling state |
| GenerationJob | id, selected source revisions, template snapshot, engine/model, status, progress, error category, draft IDs |
| ProviderConfig | id, kind, endpoint, modelID, Keychain item identifier, capabilities; no secret |
| Revision | id, reviewerID, version, snapshot or delta, timestamp |

Store originals under Application Support/specs/Sources/<UUID>/ using sanitized paths; never use original file name as an untrusted path. DB, Cache, Backups separate. Copy to temporary location, validate limits, atomically promote and commit metadata; compensate if failure and reconcile orphans on startup. Hash detects duplicates; ask before reusing or importing again. File replacement creates a new extraction revision; existing references retain locators or show stale/missing state. Deleting source must not silently delete reviewer text. Confirm destructive actions and support undo or recovery as feasible.

Use consistent SQLite backup API or closed DB snapshot (not naive live WAL copy), include originals and schema version, validate restore in staging before replacement; backups are private recovery only, never the student sharing format. Exports contain selected reviewer/deck only, no original documents, internal paths, credentials or study history by default.
