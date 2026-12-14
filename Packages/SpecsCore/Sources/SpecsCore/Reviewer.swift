import Foundation

public struct Citation: Codable, Equatable, Sendable {
    public let sourceID: UUID
    public let revision: String
    public let segmentID: UUID
    public let locator: String
    public let excerpt: String

    public init(_ segment: Segment, excerpt: String) {
        sourceID = segment.sourceID
        revision = segment.revision
        segmentID = segment.id
        locator = segment.locator
        self.excerpt = excerpt
    }

    public func resolve(in reading: Reading) -> Segment? {
        reading.segments.first {
            $0.id == segmentID && $0.sourceID == sourceID && $0.revision == revision &&
            $0.locator == locator && !$0.text.isEmpty && $0.text.contains(excerpt)
        }
    }
}

public struct Block: Identifiable, Codable, Equatable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable {
        case text, heading, list, callout, table, code, divider, reference

        public var initial: String {
            switch self {
            case .list: "• "
            case .table: "Term\tMeaning"
            case .divider: "━━━━━━━━━━━━━━━━"
            default: ""
            }
        }
    }

    public fileprivate(set) var id: UUID
    public var kind: Kind
    public var text: String
    public var citation: Citation?
    public var section: StudySection?
    public var supplemental: Bool?
    public var edited: Bool

    public init(_ kind: Kind = .text, text: String? = nil, citation: Citation? = nil) {
        id = UUID()
        self.kind = kind
        self.text = text ?? kind.initial
        self.citation = citation
        edited = false
    }
}

public struct Reviewer: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var folderID: UUID
    public var title: String
    public var blocks: [Block]
    public var version: Int
    public var plan: GenerationPlan?
    public var report: [String]?
    public var revision: Int

    public init(folderID: UUID, title: String = "Untitled Reviewer", blocks: [Block] = [Block()]) {
        id = UUID()
        self.folderID = folderID
        self.title = title
        self.blocks = blocks.isEmpty ? [Block()] : blocks
        version = 1
        revision = 0
    }

    public func duplicate() -> Reviewer {
        let copies = blocks.map { original in
            var block = original
            block.id = UUID()
            return block
        }
        var copy = Reviewer(folderID: folderID, title: title + " copy", blocks: copies)
        copy.plan = plan
        copy.report = report
        return copy
    }

    public var text: String { blocks.map(\.text).joined(separator: "\n") }

    public func location(_ index: Int) -> Int {
        blocks.prefix(index).reduce(0) { $0 + $1.text.utf16.count + 1 }
    }

    public func index(at offset: Int) -> Int {
        var start = 0
        for (index, block) in blocks.enumerated() {
            start += block.text.utf16.count
            if offset <= start { return index }
            start += 1
        }
        return blocks.count - 1
    }

    // TextKit offsets are UTF-16. Preserve untouched identities even for identical adjacent lines.
    public mutating func replace(_ range: NSRange, with replacement: String) {
        let first = index(at: range.location)
        let last = index(at: NSMaxRange(range))
        let prefix = (blocks[first].text as NSString).substring(to: range.location - location(first))
        let suffix = (blocks[last].text as NSString).substring(from: NSMaxRange(range) - location(last))
        let lines = (prefix + replacement + suffix).components(separatedBy: "\n")
        var changed = lines.map { Block(.text, text: $0) }
        if first != last && prefix.isEmpty && replacement.isEmpty && !suffix.isEmpty {
            changed[0] = blocks[last]
        } else {
            changed[0] = blocks[first]
        }
        if changed.count > 1 && last != first { changed[changed.count - 1] = blocks[last] }
        for i in changed.indices {
            if changed[i].text != lines[i] { changed[i].edited = true }
            changed[i].text = lines[i]
        }
        blocks.replaceSubrange(first...last, with: changed)
    }
}
