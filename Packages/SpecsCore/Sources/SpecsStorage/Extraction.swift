import Foundation
import PDFKit
import SpecsCore
import ZIPFoundation

enum Extraction {
    static func read(_ url: URL, source: ManagedSource, limits: ImportLimits) throws -> Reading {
        var remaining = limits.textBytes
        var segments: [Segment] = []
        var warnings: [String] = []
        func add(_ label: String, _ text: String, part: String? = nil) throws {
            try Task.checkCancellation()
            remaining -= text.utf8.count
            guard remaining >= 0, segments.count < 20_000 else { throw ManagedImportError.inputTooLarge }
            segments.append(Segment(sourceID: source.id, revision: source.contentHash,
                                    locator: "\(label) \(segments.count + 1)", part: part, text: text))
        }
        switch source.type {
        case .txt, .md:
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            var data = Data()
            while let chunk = try file.read(upToCount: 65536), !chunk.isEmpty {
                try Task.checkCancellation()
                guard chunk.count <= remaining - data.count else { throw ManagedImportError.inputTooLarge }
                data.append(chunk)
            }
            guard let text = String(data: data, encoding: .utf8), !data.contains(0)
            else { throw ManagedImportError.malformedDocument }
            for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
                try add("Section", String(line))
            }
        case .pdf:
            guard let pdf = PDFDocument(url: url), !pdf.isLocked, pdf.pageCount > 0
            else { throw ManagedImportError.malformedDocument }
            guard pdf.pageCount <= 2000 else { throw ManagedImportError.inputTooLarge }
            for index in 0..<pdf.pageCount {
                try Task.checkCancellation()
                guard let page = pdf.page(at: index) else { throw ManagedImportError.malformedDocument }
                try add("Page", page.string ?? "")
            }
            if segments.contains(where: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                warnings.append("Some pages are blank or image-only. OCR is unavailable.")
            }
        case .docx, .pptx:
            try ImportValidation.validate(url, type: source.type, bytes: Int(source.byteCount), limits: limits)
            let archive = try Archive(url: url, accessMode: .read)
            let entries = Dictionary(uniqueKeysWithValues: archive.map { ($0.path, $0) })
            var budget = limits.expandedBytes
            func parse(_ path: String, root: String) throws -> ContentXML {
                try Task.checkCancellation()
                guard let entry = entries[path], entry.type == .file else { throw ManagedImportError.malformedDocument }
                var data = Data()
                let crc = try archive.extract(entry, bufferSize: 65536) { chunk in
                    try Task.checkCancellation()
                    budget -= chunk.count
                    guard budget >= 0, chunk.count <= limits.entryBytes - data.count
                    else { throw ManagedImportError.archiveTooLarge }
                    data.append(chunk)
                }
                guard crc == entry.checksum else { throw ManagedImportError.malformedDocument }
                let observer = ContentXML()
                try ImportValidation.parse(data, observer)
                guard observer.root == root else { throw ManagedImportError.malformedDocument }
                return observer
            }
            if source.type == .docx {
                for paragraph in try parse("word/document.xml", root: "document").paragraphs {
                    try add("Paragraph", paragraph)
                }
            } else {
                let ids = try parse("ppt/presentation.xml", root: "presentation").slideIDs
                let targets = try parse("ppt/_rels/presentation.xml.rels", root: "Relationships").targets
                var used = Set<String>()
                guard !ids.isEmpty else { throw ManagedImportError.malformedDocument }
                for id in ids {
                    guard let path = targets[id], used.insert(path).inserted else { throw ManagedImportError.malformedDocument }
                    let slide = try parse(path, root: "sld")
                    try add("Slide", slide.paragraphs.joined(separator: "\n"), part: path)
                }
            }
        }
        if source.type != .md && source.type != .txt {
            warnings.append("Images and equation objects are not transcribed. Check complex layouts against the original.")
        }
        if !segments.contains(where: { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            warnings.append("No searchable text found.")
        }
        return Reading(segments: segments, warning: warnings.isEmpty ? nil : warnings.joined(separator: " "))
    }
}

private final class ContentXML: NSObject, XMLParserDelegate {
    private var depth = 0
    private var textDepth: Int?
    private var bytes = 0
    var root = ""
    var paragraphs: [String] = []
    var slideIDs: [String] = []
    var targets: [String: String] = [:]

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        depth += 1
        guard !Task.isCancelled, depth <= 128 else { parser.abortParsing(); return }
        if depth == 1 { root = name }
        let ns = namespaceURI ?? ""
        if name == "sldId", ns.hasSuffix("/presentationml/2006/main") {
            guard let id = attributes.first(where: { $0.key.hasSuffix(":id") })?.value,
                  slideIDs.count < 1024 else { parser.abortParsing(); return }
            slideIDs.append(id)
        }
        if name == "Relationship", attributes["Type"]?.hasSuffix("/slide") == true {
            guard let id = attributes["Id"], targets[id] == nil, targets.count < 1024,
                  (attributes["TargetMode"] ?? "Internal") == "Internal", let target = attributes["Target"]
            else { parser.abortParsing(); return }
            let path = target.hasPrefix("/") ? String(target.dropFirst()) : "ppt/" + target
            guard path.hasPrefix("ppt/slides/"), path.hasSuffix(".xml"), path.split(separator: "/").count == 3,
                  !path.contains("..") else { parser.abortParsing(); return }
            targets[id] = path
        }
        guard ns.hasSuffix("/wordprocessingml/2006/main") || ns.hasSuffix("/drawingml/2006/main") else { return }
        if name == "p" {
            guard paragraphs.count < 20_000 else { parser.abortParsing(); return }
            paragraphs.append("")
        }
        if name == "t" { textDepth = depth }
        if name == "tab" || name == "br" { append(name == "tab" ? "\t" : "\n", parser) }
    }

    private func append(_ string: String, _ parser: XMLParser) {
        bytes += string.utf8.count
        guard !paragraphs.isEmpty, bytes <= 4194304, !Task.isCancelled else { parser.abortParsing(); return }
        paragraphs[paragraphs.count - 1].append(string)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if textDepth != nil { append(string, parser) }
    }

    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        if textDepth != nil { append(String(decoding: data, as: UTF8.self), parser) }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if textDepth == depth { textDepth = nil }
        depth -= 1
    }
}
