# Requirements

The FR and NFR tables define v1 product requirements. Feature acceptance verifies changed functional behavior and material risks. Comprehensive verification belongs in pre-release refinement. See [testing strategy](TESTING.md).

| ID | Requirement |
|---|---|
| FR-001 | Create, rename, move and delete nested folders; prevent cycles and accidental loss. |
| FR-002 | Import PDF/PPTX/DOCX/TXT/MD with picker or drag/drop, retaining a managed copy. |
| FR-003 | Extract structured content and track processing, unsupported content and failures. |
| FR-004 | Preview sources and search source/generated text locally. |
| FR-005 | Select documents, folders or supported source ranges and exclude irrelevant content. |
| FR-006 | Configure templates, coverage, detail, organization and language; save presets. |
| FR-007 | Generate useful extractive reviewers offline and disclose missing sections. |
| FR-008 | Edit, insert, reorder, delete and convert blocks; undo/redo and autosave. |
| FR-009 | Persist source IDs and locators; open original source or show missing reference. |
| FR-010 | Configure supported cloud/local providers; store secrets in Keychain. |
| FR-011 | Support source-only and enhanced AI generation; distinguish supplemental claims. |
| FR-012 | Show cancellable job progress, errors, retries and partial results. |
| FR-013 | Regenerate a selected section with preview and explicit replacement. |
| FR-014 | Create/edit/delete decks and cards manually or from selected content. |
| FR-015 | Study cards offline with recall ratings and persisted basic schedule. |
| FR-016 | Export selected reviewers as PDF/Markdown and decks as CSV/TSV. |
| FR-017 | Provide local backup/restore; preserve originals and revisions across failures. |
| FR-018 | Never require sign-in, cloud model or backend for core local workflows. |

| ID | Non-functional requirement |
|---|---|
| NFR-001 | Explicit opt-in before external transmission; no automatic cloud fallback or telemetry. |
| NFR-002 | Secure credentials, bounded file parsing, redacted logs, untrusted model output. |
| NFR-003 | Import/generation off main actor; cancellation and predictable error states. |
| NFR-004 | Versioned schema and migration tests; atomic writes and recoverable operations. |
| NFR-005 | Native keyboard, VoiceOver, light/dark mode and scalable typography. Verification remains open for pre-release refinement. [Issue #11](https://github.com/highoncodeine/specs/issues/11) |
| NFR-006 | Platform-neutral core and tested provider abstractions; no unnecessary dependencies. |
| NFR-007 | CI runs deterministic tests and never needs live paid models. |
| NFR-008 | Correct reference resolution, with missing/unsupported citations visibly flagged. |

Performance budgets are pre-release measurement targets: typical launch under 2 s, search p95 under 300 ms for 100 documents, and autosave within 1 s after typing stops on the documented M2/16 GB baseline. Extraction must keep the UI responsive. Use representative scenarios to assess critical behavior.
