# ADR 0005 — macOS block editor feasibility

Accepted for M01-06 on 2026-12-14. Scope covers FR-008, FR-009, NFR-005, and NFR-006 at feasibility level.

## Decision

Bridge a single TextKit 2 `NSTextView` into SwiftUI for the macOS reviewer surface in 0.2. Keep ordered, versioned blocks and source references in the shared domain. A platform adapter renders them into a continuous text document, maps UTF-16 ranges back to block IDs, and translates native edits into domain commands. Keep geometry, marked text, insertion state, and native selection out of persisted data. Use one undo path for edits that span blocks, so a single user action cannot create unrelated native and domain undo entries.

SwiftUI `TextEditor` with `TextSelection` accepts a continuous cross-block range through a binding. The probe type-checked that API. A text editor per block would put the blocks in separate text inputs with separate selection and focus. The single SwiftUI editor leaves less control over edit interception, platform input composition, and mapping native ranges to structural edits. TextKit has the needed native hooks and adds no dependency. [TextKit](https://developer.apple.com/documentation/appkit/textkit) · [NSTextView](https://developer.apple.com/documentation/appkit/nstextview) · [TextEditor](https://developer.apple.com/documentation/swiftui/texteditor)

## Measured proof

Compiled and ran `scripts/spikes/textkit_blocks.swift` with Swift 6 on Xcode 27.2 and macOS 27.0.1. The offscreen checks passed for TextKit 2 availability, cross-block selection, caret movement and shift-selection across a boundary, native insertion and undo/redo, Japanese marked-text composition and commit through AppKit's input client, and accessibility text area role, label and selected range. JSON roundtrip preserved both block UUIDs and their edited contents without serializing renderer state.

One 2,000-block sample measured approximately 0.92 ms for setting the offscreen text and 0.11 ms for one edit. This measures API work in the probe. It does not measure on-screen layout, scrolling, or typing latency.

## Remaining 0.2 work

Implement the coordinator and verify cross-block deletion, structural undo, native keyboard dispatch, installed IMEs, paste, reference attachments and VoiceOver reading order in the integrated view. Measure interactive typing, layout and scrolling at reviewer sizes. Verify snapshot recovery separately. This spike includes no production reviewer or editor surface.
