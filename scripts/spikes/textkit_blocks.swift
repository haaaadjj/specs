import AppKit
import Foundation
import SwiftUI

private struct Block: Codable, Equatable {
    var id: UUID
    var text: String
}

private struct Document: Codable, Equatable {
    var schemaVersion = 1
    var blocks: [Block]

    var rendered: String { blocks.map(\.text).joined(separator: "\n") }
}

@MainActor
private final class ProbeTextView: NSTextView {
    let history = UndoManager()
    override var undoManager: UndoManager? { history }
}

private struct ProbeFailure: Error, CustomStringConvertible {
    var description: String
}

@main
struct TextKitBlocks {
    @MainActor
    static func main() throws {
        _ = NSApplication.shared
        let original = Document(blocks: [
            Block(id: UUID(), text: "Heading"),
            Block(id: UUID(), text: "Body text")
        ])
        let view = ProbeTextView(usingTextLayoutManager: true)
        view.allowsUndo = true
        view.history.groupsByEvent = false
        view.string = original.rendered

        let crossing = NSRange(location: 6, length: 3)
        guard let indices = Range(crossing, in: original.rendered) else {
            throw ProbeFailure(description: "Invalid cross-block fixture range")
        }
        // The SwiftUI comparison covers the binding API only, with no mounted view.
        let swiftUISelection = TextSelection(range: indices)
        _ = TextEditor(text: .constant(original.rendered), selection: .constant(swiftUISelection))
        try require(view.textLayoutManager != nil, "TextKit 2 available")
        view.setSelectedRange(crossing)
        try require(view.selectedRange() == crossing, "Cross-block selection retained")
        view.setSelectedRange(NSRange(location: 7, length: 0))
        view.moveRight(nil)
        try require(view.selectedRange() == NSRange(location: 8, length: 0), "Caret crosses block boundary")
        view.moveLeftAndModifySelection(nil)
        try require(view.selectedRange() == NSRange(location: 7, length: 1), "Keyboard selection extends across boundary")

        view.setAccessibilityLabel("Reviewer content")
        try require(view.accessibilityRole() == .textArea, "Native text area role")
        try require(view.accessibilityLabel() == "Reviewer content", "Reviewer content label")
        try require(view.accessibilitySelectedTextRange() == view.selectedRange(), "Selected range exposed for accessibility")

        view.setSelectedRange(NSRange(location: original.rendered.utf16.count, length: 0))
        view.history.beginUndoGrouping()
        view.insertText("!", replacementRange: view.selectedRange())
        view.history.endUndoGrouping()
        try require(view.string == original.rendered + "!", "Native insertion")
        view.history.undo()
        try require(view.string == original.rendered, "Native undo")
        view.history.redo()
        try require(view.string == original.rendered + "!", "Native redo")

        view.history.beginUndoGrouping()
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0),
                           replacementRange: NSRange(location: view.string.utf16.count, length: 0))
        try require(view.hasMarkedText() && view.markedRange().length == 1, "Marked text composition")
        view.insertText("仮", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.history.endUndoGrouping()
        try require(!view.hasMarkedText() && view.string.hasSuffix("!仮"), "Marked text commit")

        var edited = original
        // The adapter's edit range identifies the second block. Its UUID comes from the model.
        edited.blocks[1].text += "!仮"
        try require(edited.rendered == view.string, "Projection agrees with the block edit")
        let bytes = try JSONEncoder().encode(edited)
        let reopened = try JSONDecoder().decode(Document.self, from: bytes)
        try require(reopened == edited && reopened.blocks.map(\.id) == original.blocks.map(\.id),
                    "Versioned JSON roundtrip preserves IDs")

        let large = Document(blocks: (0..<2_000).map {
            Block(id: UUID(), text: "Synthetic reviewer paragraph \($0): relations, graphs, and Unicode 🌱.")
        })
        let longView = NSTextView(usingTextLayoutManager: true)
        let clock = ContinuousClock()
        let started = clock.now
        longView.string = large.rendered
        let setup = started.duration(to: clock.now)
        let editStart = clock.now
        longView.insertText("X", replacementRange: NSRange(location: 5, length: 0))
        let edit = editStart.duration(to: clock.now)
        try require(longView.string.utf16.count == large.rendered.utf16.count + 1, "2,000-block edit retained")
        print("2,000 blocks: offscreen setup \(setup), one edit \(edit)")
    }

    private static func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else { throw ProbeFailure(description: message) }
        print("PASS: \(message)")
    }
}
