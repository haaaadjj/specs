import Foundation
import PDFKit
import SpecsCore
import ZIPFoundation

public struct ImportLimits: Sendable {
    public let fileBytes: Int
    public let textBytes: Int
    public let archiveEntries: Int
    public let entryBytes: Int
    public let expandedBytes: Int
    public let expansionRatio: UInt64

    public init(fileBytes: Int = 64 * 1_024 * 1_024, textBytes: Int = 4 * 1_024 * 1_024,
                archiveEntries: Int = 1_024, entryBytes: Int = 16 * 1_024 * 1_024,
                expandedBytes: Int = 128 * 1_024 * 1_024, expansionRatio: UInt64 = 200) {
        self.fileBytes = max(1, fileBytes)
        self.textBytes = max(1, textBytes)
        self.archiveEntries = max(1, archiveEntries)
        self.entryBytes = max(1, entryBytes)
        self.expandedBytes = max(1, expandedBytes)
        self.expansionRatio = max(1, expansionRatio)
    }
}

enum ImportValidation {
    static func validate(_ url: URL, type: ManagedDocumentType, bytes: Int, limits: ImportLimits) throws {
        try Task.checkCancellation()
        switch type {
        case .pdf:
            let reader = try FileHandle(forReadingFrom: url)
            defer { try? reader.close() }
            guard try reader.read(upToCount: 5) == Data("%PDF-".utf8),
                  let pdf = PDFDocument(url: url), pdf.pageCount > 0, !pdf.isLocked
            else { throw ManagedImportError.malformedDocument }
        case .txt, .md:
            guard bytes <= limits.textBytes else { throw ManagedImportError.inputTooLarge }
            let data = try Data(contentsOf: url)
            guard !data.contains(0), String(data: data, encoding: .utf8) != nil
            else { throw ManagedImportError.malformedDocument }
        case .pptx, .docx:
            do {
                try validateOffice(url, type: type, bytes: bytes, limits: limits)
            } catch let error as ManagedImportError {
                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw ManagedImportError.malformedDocument
            }
        }
        try Task.checkCancellation()
    }

    private static func validateOffice(_ url: URL, type: ManagedDocumentType, bytes: Int, limits: ImportLimits) throws {
        let expectedCount = try directoryCount(url, bytes: bytes)
        guard expectedCount <= limits.archiveEntries else { throw ManagedImportError.archiveTooLarge }
        let archive = try Archive(url: url, accessMode: .read)
        let main = type == .pptx ? "ppt/presentation.xml" : "word/document.xml"
        let types = "[Content_Types].xml"
        let relationships = "_rels/.rels"
        var expanded: UInt64 = 0
        var names: Set<String> = []
        var headers: [String: Data] = [:]
        for entry in archive {
            try Task.checkCancellation()
            let name = entry.path
            let path = entry.type == .directory && name.hasSuffix("/") ? String(name.dropLast()) : name
            let parts = path.split(separator: "/", omittingEmptySubsequences: false)
            guard entry.type != .symlink, !path.contains("\\"), !path.contains(":"),
                  path.rangeOfCharacter(from: .controlCharacters) == nil,
                  parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
                  names.insert(path).inserted else { throw ManagedImportError.unsafeArchive }
            guard names.count <= expectedCount else { throw ManagedImportError.malformedDocument }
            let size = entry.uncompressedSize
            let allowed = max(1, entry.compressedSize).multipliedReportingOverflow(by: limits.expansionRatio)
            guard size <= UInt64(limits.entryBytes), size <= UInt64(limits.expandedBytes) - expanded,
                  allowed.overflow || size <= allowed.partialValue else { throw ManagedImportError.archiveTooLarge }
            let inspectXML = path == main || path == types || path == relationships
            if inspectXML && entry.type != .file { throw ManagedImportError.malformedDocument }
            var bytesRead: UInt64 = 0
            var xml = Data()
            let checksum = try archive.extract(entry, bufferSize: 64 * 1_024) { chunk in
                try Task.checkCancellation()
                guard UInt64(chunk.count) <= size - bytesRead else { throw ManagedImportError.archiveTooLarge }
                bytesRead += UInt64(chunk.count)
                if inspectXML { xml.append(chunk) }
            }
            guard bytesRead == size, checksum == entry.checksum else { throw ManagedImportError.malformedDocument }
            expanded += size
            if inspectXML { headers[path] = xml }
        }
        guard names.count == expectedCount, let content = headers[types], let root = headers[relationships],
              let document = headers[main] else { throw ManagedImportError.malformedDocument }
        let mainType = type == .pptx
            ? "application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"
            : "application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"
        let typesDocument = try xmlRoot(content)
        let rootDocument = try xmlRoot(root)
        let mainDocument = try xmlRoot(document)
        let rootNamespace = "http://schemas.openxmlformats.org/\(type == .pptx ? "presentationml" : "wordprocessingml")/2006/main"
        guard typesDocument.matches("Types", "http://schemas.openxmlformats.org/package/2006/content-types"),
              typesDocument.contentTypes["/\(main)"] == mainType,
              rootDocument.matches("Relationships", "http://schemas.openxmlformats.org/package/2006/relationships"),
              rootDocument.officeTarget == main || rootDocument.officeTarget == "/\(main)",
              mainDocument.matches(type == .pptx ? "presentation" : "document", rootNamespace)
        else { throw ManagedImportError.malformedDocument }
    }

    private static func xmlRoot(_ data: Data) throws -> OfficeXML {
        let observer = OfficeXML()
        try parse(data, observer)
        return observer
    }

    static func parse(_ data: Data, _ observer: XMLParserDelegate) throws {
        guard let xml = String(data: data, encoding: .utf8), !data.contains(0),
              !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY")
        else { throw ManagedImportError.unsafeArchive }
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = observer
        let valid = parser.parse()
        try Task.checkCancellation()
        guard valid else { throw ManagedImportError.malformedDocument }
    }

    private static func directoryCount(_ url: URL, bytes: Int) throws -> Int {
        let length = min(bytes, 65_557)
        guard length >= 22 else { throw ManagedImportError.malformedDocument }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        try file.seek(toOffset: UInt64(bytes - length))
        let tail = Array(try file.read(upToCount: length) ?? Data())
        guard tail.count == length else { throw ManagedImportError.malformedDocument }
        for offset in stride(from: length - 22, through: 0, by: -1) {
            guard tail[offset...offset + 3].elementsEqual([0x50, 0x4b, 0x05, 0x06]) else { continue }
            func number(_ delta: Int, _ width: Int) -> UInt64 {
                (0..<width).reduce(0) { $0 | UInt64(tail[offset + delta + $1]) << ($1 * 8) }
            }
            guard offset + 22 + Int(number(20, 2)) == length else { continue }
            let count = number(10, 2)
            guard number(4, 2) == 0, number(6, 2) == 0, number(8, 2) == count,
                  count > 0, count < 65_535, number(12, 4) + number(16, 4) == UInt64(bytes - length + offset)
            else { throw ManagedImportError.malformedDocument }
            return Int(count)
        }
        throw ManagedImportError.malformedDocument
    }
}

private final class OfficeXML: NSObject, XMLParserDelegate {
    private var root: (String, String)?
    private var depth = 0
    private(set) var contentTypes: [String: String] = [:]
    private(set) var officeTarget: String?

    func matches(_ name: String, _ namespace: String) -> Bool { root?.0 == name && root?.1 == namespace }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        let namespace = namespaceURI ?? ""
        depth += 1
        if Task.isCancelled || depth > 128 { parser.abortParsing(); return }
        if depth == 1 { root = (name, namespace) }
        guard depth == 2 else { return }
        if name == "Override", matches("Types", namespace),
           let part = attributes["PartName"], let type = attributes["ContentType"] {
            guard contentTypes[part] == nil else { parser.abortParsing(); return }
            contentTypes[part] = type
        }
        if name == "Relationship", matches("Relationships", namespace),
           attributes["Type"] == "http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument",
           attributes["TargetMode"] == nil || attributes["TargetMode"] == "Internal" {
            guard officeTarget == nil else { parser.abortParsing(); return }
            officeTarget = attributes["Target"]
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        depth -= 1
    }
}
