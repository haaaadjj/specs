# ADR 0004 — Library storage and recovery

Accepted for M01-02 on 2026-12-14. Scope covers NFR-002, NFR-004, NFR-006, and the storage foundation for FR-017.

## Decision

Use macOS system SQLite behind an actor-owned library repository. Keep the domain models and repository interface independent of SQLite, AppKit, and SwiftUI. Bind values, enable foreign keys for each connection, and serialize mutations. Use WAL and an explicit, transactional `user_version` migration sequence. Reject an unsupported future version before migration, and never recreate or reset a database after an open or migration error. Use the SQLite backup API or a coordinated closed-store snapshot when implementing private backup.

System SQLite gives the app explicit schema, transaction, and FTS5 control with no external package or redistributed database library. SQLite upstream is public domain and the linked binary is supplied with the OS. GRDB is an actively maintained MIT-licensed alternative with a migration API and safer Swift bindings. Its benefits do not justify adding a package for the initial small schema. SwiftData and Core Data provide native object persistence and migrations, but an independently managed FTS5 index would add synchronization and recovery boundaries. JSON snapshots would require an additional index and custom transactional behavior. Revisit the adapter if its maintenance cost changes. [SQLite license](https://sqlite.org/copyright.html) · [SQLite FTS5](https://www.sqlite.org/fts5.html) · [GRDB project and releases](https://github.com/groue/GRDB.swift) · [GRDB license](https://github.com/groue/GRDB.swift/blob/master/LICENSE) · [SwiftData migration API](https://developer.apple.com/documentation/swiftdata/schemamigrationplan)

## Reproduced evidence

Run `/usr/bin/python3 scripts/spikes/storage_recovery.py` on macOS. Four tests passed in 0.404 seconds on the development host with Apple SQLite 3.54.0. A failed migration rolled back its DDL and version change. A subsequent migration preserved the row after reopen. A future schema remained intact and was rejected. A synthetic FTS5 query returned one match. A separate process exited without cleanup before and after promotion, and on both reopens the uncommitted row was absent, SQLite integrity passed, and the original remained recoverable. These results cover interrupted processes and the development host. Power-loss durability and macOS 15 runtime verification remain separate review work.

## Directory layout and recovery

Use the sandbox's Application Support directory with a private `specs` root. Store the SQLite database and sidecars in `DB/`, managed originals at `Sources/<UUID>/original`, working copies in `Staging/<UUID>/`, and quarantined originals in `Recovery/`. Keep `Cache/` and `Backups/` separate. Internal paths use validated generated IDs. Store the original display name as metadata. Keep staging, promotion, and recovery on the same filesystem. Reject symlinks at managed boundaries and skip reconciliation while a live writer owns the staging area.

| Observed state | Action on reopen |
| --- | --- |
| Committed row and matching managed original | Keep both. |
| Staged copy with no committed row | Move to Recovery after an interrupted run. On explicit cancellation, remove the job's own staging copy before reporting cancellation. |
| Promoted original with no committed row | Quarantine under a unique recovery path. Preserve bytes and report the interrupted import. |
| Committed row with missing or invalid original | Preserve metadata and report a recoverable missing-original state. Exclude it from ready reads. |
| Database cannot be read or uses a future schema | Stop reconciliation and writes. Preserve the entire directory for recovery. |

Validate the staged copy before promotion. Promote atomically and commit metadata only after the managed copy exists. On a write error, confirm the commit state before compensation. Leave ambiguous copies for reconciliation. M01-04 implements these rules with a library-scoped writer lock, the initial folder table, and a version 2 source migration. Full-text search and backup implementation remain in their assigned tasks.
