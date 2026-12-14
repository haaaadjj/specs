# Export and private backup

Requirements: FR-016 FR-017 NFR-004

## Scope
PDF/Markdown reviewers, CSV/TSV decks; private backup and recovery, no sharing packages.

## Acceptance criteria
- PDF pagination readable.
- Markdown contains selected blocks and citation labels.
- CSV/TSV preserve separators/newlines/Unicode and mitigate spreadsheet formula injection with documented behavior.
- export excludes secrets/originals/history.
- consistent backup restores into staging.
- failed restore leaves current data intact.
