import Foundation

public struct Segment: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let sourceID: UUID
    public let revision: String
    public let locator: String
    public let part: String?
    public let text: String

    public init(sourceID: UUID, revision: String, locator: String, part: String? = nil, text: String) {
        self.id = UUID()
        self.sourceID = sourceID
        self.revision = revision
        self.locator = locator
        self.part = part
        self.text = text
    }
}

public struct Reading: Codable, Sendable {
    public let segments: [Segment]
    public let warning: String?

    public init(segments: [Segment], warning: String?) {
        self.segments = segments
        self.warning = warning
    }
}
