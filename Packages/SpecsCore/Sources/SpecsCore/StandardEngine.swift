import Foundation

public enum StudySection: String, Codable, Sendable, CaseIterable {
    case concepts, definitions, lists, examples, questions

    public func title(_ language: Preset.Language) -> String {
        if language == .english { return rawValue.capitalized }
        switch self {
        case .concepts: return "Mga konsepto"
        case .definitions: return "Mga kahulugan"
        case .lists: return "Mga listahan"
        case .examples: return "Mga halimbawa"
        case .questions: return "Mga tanong"
        }
    }
}

public struct Preset: Identifiable, Codable, Equatable, Sendable {
    public enum Coverage: String, CaseIterable, Codable, Sendable { case focused, balanced, comprehensive }
    public enum Detail: String, CaseIterable, Codable, Sendable { case concise, balanced, detailed }
    public enum Language: String, CaseIterable, Codable, Sendable { case english, filipino }

    public var id = UUID()
    public var name = "Lecture review"
    public var coverage = Coverage.balanced
    public var detail = Detail.balanced
    public var language = Language.english
    public var sections = StudySection.allCases

    public init() {}
}

public struct SelectionSnapshot: Codable, Equatable, Sendable {
    public let sourceID: UUID
    public let revision: String
    public let segmentIDs: [UUID]

    public init(source: ManagedSource, segments: [Segment]) {
        sourceID = source.id
        revision = source.contentHash
        segmentIDs = segments.map(\.id)
    }

    public func resolve(_ reading: Reading) throws -> [Segment] {
        let selected = Set(segmentIDs)
        let result = reading.segments.filter {
            $0.sourceID == sourceID && $0.revision == revision && selected.contains($0.id)
        }
        guard !result.isEmpty, result.map(\.id) == segmentIDs else { throw GenerationFailure.stale }
        return result
    }
}

public struct GenerationPlan: Codable, Equatable, Sendable {
    public var preset: Preset
    public let sources: [SelectionSnapshot]
    public let engine: String
    public let provider: ModelProfile?
    public let enhanced: Bool?
    public let version: Int

    public init(preset: Preset, sources: [SelectionSnapshot], provider: ModelProfile? = nil, enhanced: Bool = false) {
        self.preset = preset
        self.sources = sources
        self.provider = provider
        self.enhanced = provider == nil ? false : enhanced
        engine = provider?.kind.rawValue ?? "standard-source-only"
        version = 1
    }
}

public enum GenerationFailure: LocalizedError, Equatable {
    case stale, empty, limit, invalid

    public var errorDescription: String? {
        switch self {
        case .stale: "Source text is missing or has changed. Check your selection."
        case .empty: "No searchable text in the selected ranges."
        case .limit: "Choose a smaller range to stay within the processing limit."
        case .invalid: "The template or generated references could not be validated."
        }
    }
}

public struct GenerationResult: Sendable {
    public var blocks: [Block] = []
    public var report: [String] = []
    public var partial = false
}

public protocol GenerationEngine: Sendable {
    func generate(_ plan: GenerationPlan, readings: [UUID: Reading],
                  progress: @Sendable (Double) -> Void) async throws -> GenerationResult
}

public actor StandardEngine: GenerationEngine {
    public init() {}

    private struct Topic {
        let segment: Segment
        let lines: [String]
        let score: Int
        let ordinal: Int
        let group: String
        let raw: String
    }

    private func matches(_ line: String, _ section: StudySection) -> Bool {
        let lower = line.lowercased()
        switch section {
        case .concepts, .questions: return true
        case .definitions:
            // Explicit examples and list items can also contain colons or copulas.
            guard !matches(line, .examples), !matches(line, .lists) else { return false }
            return [" is ", " are ", " means ", " refers to ", " ay ", ": "].contains { lower.contains($0) }
        case .examples:
            return ["example", "e.g.", "for instance", "halimbawa"].contains { lower.contains($0) }
        case .lists:
            return ["•", "- ", "* "].contains { lower.hasPrefix($0) } ||
                lower.prefix(6).contains(where: { $0.isNumber }) && (lower.prefix(6).contains(".") || lower.prefix(6).contains(")"))
        }
    }

    private func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00ad}", with: "")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private func key(_ text: String) -> String {
        text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "#•* .!?"))
    }

    private func passages(_ segment: Segment) throws -> [(String, String)] {
        var result: [(String, String)] = []
        var pending = ""
        func finish() {
            let text = normalized(pending).replacingOccurrences(of: #"(?<=\p{Ll})- (?=\p{Ll})"#,
                                                               with: "", options: .regularExpression)
            if !text.isEmpty { result.append((text, pending)) }
            pending = ""
        }
        for raw in segment.text.components(separatedBy: "\n") {
            try Task.checkCancellation()
            guard raw.utf8.count <= 65536 else { throw GenerationFailure.limit }
            let text = normalized(raw)
            let lower = text.lowercased()
            if !text.contains(where: \.isLetter) || lower.contains("©") ||
                lower.contains("all rights reserved") || lower.hasPrefix("copyright") ||
                lower.range(of: #"^(?:(?:slide|page|lecture|chapter|week)\s*#?\d+(?:\s*(?:of|/)\s*\d+)?[.:]?|(?:presented by|prepared by|instructor|professor|author|course code|date|semester|academic year|submitted by)\b.*|(?:https?://|www\.)\S+|\S+@\S+)$"#,
                            options: .regularExpression) != nil {
                finish()
                continue
            }
            let continued = !pending.isEmpty && !pending.hasPrefix("#") &&
                !matches(text, .lists) && (pending.hasSuffix("-") ||
                (text.first?.isLowercase == true && !".!?:;".contains(pending.last ?? ".")))
            if !continued { finish() }
            pending += (pending.isEmpty ? "" : "\n") + raw
            guard pending.utf8.count <= 65536 else { throw GenerationFailure.limit }
        }
        finish()
        return result
    }

    private func question(_ passage: String, language: Preset.Language) -> String {
        let en = language == .english
        if let separator = passage.range(of: #"(?i)\s+(?:is|are|means|refers to|ay)\s+|:\s+"#, options: .regularExpression) {
            let term = passage[..<separator.lowerBound]
            if !term.isEmpty, term.count < 80, !matches(passage, .examples) {
                return en ? "How does the source define \(term)?" : "Ano ang kahulugan ng \(term) ayon sa teksto?"
            }
        }
        let cue = passage.split(separator: " ").prefix(6).joined(separator: " ")
        return en ? "What does the source say about “\(cue)”?" : "Ano ang sinasabi ng teksto tungkol sa “\(cue)”?"
    }

    private func outline(_ plan: GenerationPlan, _ readings: [UUID: Reading]) throws -> [Topic] {
        var topics: [Topic] = []
        var seen = Set<String>()
        var budget = 8 * 1024 * 1024
        for source in plan.sources {
            guard let reading = readings[source.sourceID] else { throw GenerationFailure.stale }
            var heading: String?
            for segment in try source.resolve(reading) {
                try Task.checkCancellation()
                budget -= segment.text.utf8.count
                guard budget >= 0 else { throw GenerationFailure.limit }
                for (line, raw) in try passages(segment) {
                    try Task.checkCancellation()
                    guard topics.count < 20000 else { throw GenerationFailure.limit }
                    let identity = key(line)
                    guard !identity.isEmpty, seen.insert(identity).inserted else { continue }
                    if line.hasPrefix("#") { heading = identity }
                    let subject = identity.split(separator: " ").prefix(5).joined(separator: " ")
                    let group = heading ?? subject
                    var sentences: [String] = []
                    line.enumerateSubstrings(in: line.startIndex..<line.endIndex, options: .bySentences) { part, _, _, _ in
                        if let part { sentences.append(part.trimmingCharacters(in: .whitespaces)) }
                    }
                    let score = (line.hasPrefix("#") ? 4 : 0) + (matches(line, .definitions) ? 2 : 0)
                        + (matches(line, .examples) || matches(line, .lists) ? 1 : 0)
                    topics.append(Topic(segment: segment, lines: sentences.isEmpty ? [line] : sentences,
                                        score: score, ordinal: topics.count, group: group, raw: raw))
                }
            }
        }
        guard !topics.isEmpty else { throw GenerationFailure.empty }
        return topics
    }

    public func generate(_ plan: GenerationPlan, readings: [UUID: Reading],
                         progress: @Sendable (Double) -> Void) async throws -> GenerationResult {
        let preset = plan.preset
        guard plan.version == 1, plan.engine == "standard-source-only", !preset.sections.isEmpty,
              Set(preset.sections).count == preset.sections.count else { throw GenerationFailure.invalid }
        let topics = try outline(plan, readings)
        let ranked = topics.sorted { $0.score == $1.score ? $0.ordinal < $1.ordinal : $0.score > $1.score }
        var groups = Set<String>()
        let order = ranked.compactMap { groups.insert($0.group).inserted ? $0.group : nil }
        let breadth: Int
        switch preset.coverage {
        case .focused: breadth = (order.count + 2) / 3
        case .balanced: breadth = (2 * order.count + 2) / 3
        case .comprehensive: breadth = order.count
        }
        let chosen = Set(order.prefix(breadth))
        let selected = topics.filter { chosen.contains($0.group) }
        let count = selected.count
        let depth = preset.detail == .concise ? 1 : preset.detail == .balanced ? 2 : 4
        var result = GenerationResult()
        var covered = Set<String>()
        var used = Set<String>()
        var remaining = 4 * 1024 * 1024
        progress(0.1)
        for (number, section) in preset.sections.enumerated() {
            let title = section.title(preset.language)
            var blocks: [Block] = []
            for (i, topic) in selected.enumerated() {
                if Task.isCancelled { result.partial = true; break }
                if i % 32 == 0 {
                    progress(0.1 + 0.9 * (Double(number) + Double(i) / Double(count)) / Double(preset.sections.count))
                }
                if section == .concepts && preset.sections.contains(where: { specific in
                    specific != .concepts && specific != .questions && topic.lines.contains { matches($0, specific) }
                }) { continue }
                guard let start = topic.lines.firstIndex(where: { matches($0, section) }) else { continue }
                let evidence = topic.lines.dropFirst(start).prefix(depth)
                let excerpt = evidence.joined(separator: " ")
                guard !excerpt.isEmpty else { continue }
                let text = section == .questions ? question(excerpt, language: preset.language) : excerpt
                guard used.insert(text.lowercased()).inserted else { continue }
                remaining -= text.utf8.count + excerpt.utf8.count
                if remaining < 0 || result.blocks.count + blocks.count >= 5000 {
                    result.partial = true
                    break
                }
                guard topic.segment.text.contains(topic.raw) else { throw GenerationFailure.invalid }
                let citation = Citation(topic.segment, excerpt: topic.segment.text.contains(excerpt) ? excerpt : topic.raw)
                let kind: Block.Kind = section == .lists ? .list : section == .questions ? .callout : .text
                blocks.append(Block(kind, text: text, citation: citation))
                if section != .questions { covered.insert(topic.group) }
            }
            if !blocks.isEmpty {
                var heading = Block(.heading, text: title)
                heading.section = section
                result.blocks.append(heading)
                result.blocks += blocks
            }
            result.report.append("\(title) · " + (blocks.isEmpty ? "No distinct matching material" : "\(blocks.count) blocks"))
            if result.partial { break }
        }
        result.report.insert("\(covered.count) of \(groups.count) study topics represented in notes. \(groups.count - breadth) excluded by breadth.", at: 0)
        if result.partial { result.report.append(Task.isCancelled ? "Cancelled · partial draft" : "Output limit reached · partial draft") }
        progress(1)
        return result
    }
}
