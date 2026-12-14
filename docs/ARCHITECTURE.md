# Architecture

## Baseline and evidence gates
Swift 6 language mode, SwiftUI, AppKit/TextKit for desktop editing; macOS 15+ Apple Silicon initially. Build with Xcode 26 SDK or a later supported toolchain. Gate optional Apple Foundation Models on macOS 26+ and runtime availability of the on-device model. Record the build host and toolchain in M0.1 and verify the macOS 15 runtime at the release review. Shared Swift code must not import AppKit. iOS UI is not implemented now.

Modular monolith: one app and one local Swift package initially, not microservices. Logical modules can be split later based on measured need.

```
App/macOS/ (SwiftUI, AppKit bridges, dependency composition)
       -> Packages/SpecsCore/ (domain, use cases, service contracts)
       -> App/macOS/Infrastructure/ (storage, document adapters, platform APIs)
```

Domain/use cases depend on protocols, not UI or concrete providers. Composition root injects adapters. Keep models, parser normalization, template assembly and study scheduling testable without UI. Platform-neutral implementations can move into SpecsCore as appropriate. Use Swift concurrency, actor-isolated job/storage state and main-actor views. Keep persisted data independent of renderer and provider JSON.

## Services
- LibraryRepository / SourceStore: transactional metadata and managed originals.
- DocumentExtractor: typed extraction results with stable page/slide/section locators, warnings and errors. PDFKit; ZIP + bounded Open XML parsing for PPTX/DOCX; plain text. Quick Look where supported; exact slide jump requires separate feasibility test.
- SearchIndex: SQLite FTS5 over normalized segments and reviewer blocks.
- GenerationEngine: async structured output and cancellation; StandardEngine, LocalProvider, CloudProvider. Provider capabilities and endpoint validation; no model tools.
- ReviewerRepository / Editor: stable block IDs, document revisions and atomic edits.
- StudyScheduler: pure deterministic date/rating logic.
- Exporter: formats independent of editing UI, native printing/PDF pipeline, safe CSV quoting.

Use system SQLite behind the actor-owned repository selected in [ADR 0004](adr/0004-library-storage.md). Use SPM and track app Package.resolved when a remote dependency is introduced. Document third-party dependencies and licenses. Store in Application Support with Keychain secrets. No service server. Use sandbox-compatible user-selected file access and outbound network only as needed.

## ADR process
Record alternatives, tradeoffs, decision, status and date in docs/adr. Resolve editor approach, database, OS/toolchain, signing and license before dependent implementation. See [ADR 0001](adr/0001-baseline.md), [ADR 0002](adr/0002-bootstrap-boundaries.md), and [ADR 0003](adr/0003-native-shell.md). [ADR 0005](adr/0005-block-editor-feasibility.md) records the TextKit 2 approach and the remaining integration work. The parser decision remains gated by its 0.1 spike.
