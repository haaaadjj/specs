import AppKit
import CoreText
import Foundation
import PDFKit
import QuickLookThumbnailing
import ZIPFoundation

private let byteLimit = 65_536
private let drawing = "http://schemas.openxmlformats.org/drawingml/2006/main"
private let word = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
private let presentation = "http://schemas.openxmlformats.org/presentationml/2006/main"
private let office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
private let relationships = "http://schemas.openxmlformats.org/package/2006/relationships"

private enum ProbeError: Error, Equatable {
    case oversized, unsupported, malformed, failed(String)
}

private func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw ProbeError.failed(message) }
    print("PASS: \(message)")
}

private func boundedData(_ url: URL) throws -> Data {
    try Task.checkCancellation()
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    let data = try handle.read(upToCount: byteLimit + 1) ?? Data()
    guard data.count <= byteLimit else { throw ProbeError.oversized }
    return data
}

private func openArchive(_ url: URL) throws -> Archive {
    let data = try boundedData(url)
    let archive = try Archive(data: data, accessMode: .read)
    var bytes: UInt64 = 0
    var names: Set<String> = []
    for entry in archive {
        try Task.checkCancellation()
        let path = entry.path
        guard entry.type == .file, names.count < 64, names.insert(path).inserted,
              !path.hasPrefix("/"), !path.contains("\\"), !path.contains(":"),
              path.split(separator: "/", omittingEmptySubsequences: false)
              .allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." })
        else { throw ProbeError.unsupported }
        guard entry.uncompressedSize <= UInt64(byteLimit) - bytes else { throw ProbeError.oversized }
        bytes += entry.uncompressedSize
    }
    guard names.contains("[Content_Types].xml") else { throw ProbeError.malformed }
    return archive
}

private func readPart(_ name: String, from archive: Archive) throws -> Data {
    try Task.checkCancellation()
    guard let entry = archive[name] else { throw ProbeError.malformed }
    var data = Data()
    _ = try archive.extract(entry, bufferSize: 4_096) { chunk in
        try Task.checkCancellation()
        guard chunk.count <= byteLimit - data.count else { throw ProbeError.oversized }
        data.append(chunk)
    }
    guard data.count == entry.uncompressedSize else { throw ProbeError.malformed }
    return data
}

private final class XMLEvents: NSObject, XMLParserDelegate {
    let start: (String, String, [String: String]) -> Void
    let text: (String) -> Void
    let end: (String, String) -> Void

    init(start: @escaping (String, String, [String: String]) -> Void,
         text: @escaping (String) -> Void, end: @escaping (String, String) -> Void) {
        self.start = start
        self.text = text
        self.end = end
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        if Task.isCancelled { parser.abortParsing(); return }
        start(namespaceURI ?? "", name, attributes)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text(string) }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        end(namespaceURI ?? "", name)
    }

    func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? { nil }
}

private func parse(
    _ data: Data, start: @escaping (String, String, [String: String]) -> Void = { _, _, _ in },
    text: @escaping (String) -> Void = { _ in }, end: @escaping (String, String) -> Void = { _, _ in }
) throws {
    try Task.checkCancellation()
    guard let xml = String(data: data, encoding: .utf8), !xml.utf8.contains(0),
          !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY") else { throw ProbeError.unsupported }
    let observer = XMLEvents(start: start, text: text, end: end)
    let parser = XMLParser(data: data)
    parser.shouldProcessNamespaces = true
    parser.shouldResolveExternalEntities = false
    parser.externalEntityResolvingPolicy = .never
    parser.delegate = observer
    let valid = parser.parse()
    try Task.checkCancellation()
    guard valid else { throw ProbeError.malformed }
}

private func paragraphs(_ data: Data, namespace: String) throws -> [String] {
    var insideText = false
    var current: String?
    var values: [String] = []
    try parse(data) { uri, name, _ in
        guard uri == namespace else { return }
        if name == "p" { current = "" }
        if name == "t" { insideText = true }
    } text: { string in
        if insideText { current?.append(string) }
    } end: { uri, name in
        guard uri == namespace else { return }
        if name == "t" { insideText = false }
        if name == "p", let completed = current {
            values.append(completed)
            current = nil
        }
    }
    return values
}

private func slides(_ archive: Archive) throws -> [(part: String, text: String)] {
    var orderedIDs: [String] = []
    var targets: [String: String] = [:]
    try parse(readPart("ppt/presentation.xml", from: archive)) { uri, name, attributes in
        if uri == presentation, name == "sldId", let id = attributes["r:id"] { orderedIDs.append(id) }
    }
    try parse(readPart("ppt/_rels/presentation.xml.rels", from: archive)) { uri, name, attributes in
        guard uri == relationships, name == "Relationship", attributes["Type"] == "\(office)/slide",
              attributes["TargetMode"] == nil || attributes["TargetMode"] == "Internal",
              let id = attributes["Id"], let target = attributes["Target"],
              target.range(of: #"^slides/slide[0-9]+\.xml$"#, options: .regularExpression) != nil
        else { return }
        targets[id] = "ppt/\(target)"
    }
    guard !orderedIDs.isEmpty else { throw ProbeError.malformed }
    return try orderedIDs.map { id in
        guard let part = targets[id] else { throw ProbeError.malformed }
        return (part, try paragraphs(readPart(part, from: archive), namespace: drawing).joined(separator: "\n"))
    }
}

private func textSections(_ url: URL) throws -> [String] {
    guard let text = String(data: try boundedData(url), encoding: .utf8) else { throw ProbeError.unsupported }
    return text.components(separatedBy: "\n\n").filter { !$0.isEmpty }
}

private func makePDF(_ url: URL, imageOnly: Bool) throws {
    var size = CGRect(x: 0, y: 0, width: 300, height: 200)
    guard let context = CGContext(url as CFURL, mediaBox: &size, nil) else { throw ProbeError.malformed }
    defer { context.closePDF() }
    for text in imageOnly ? [""] : ["First PDF page", "Second PDF page"] {
        context.beginPDFPage(nil)
        if imageOnly {
            guard let bitmap = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
                                         space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw ProbeError.malformed }
            bitmap.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
            bitmap.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
            guard let image = bitmap.makeImage() else { throw ProbeError.malformed }
            context.draw(image, in: CGRect(x: 20, y: 20, width: 100, height: 100))
        } else {
            context.textPosition = CGPoint(x: 30, y: 100)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text)), context)
        }
        context.endPDFPage()
    }
}

private func reject(_ expected: ProbeError? = nil, _ label: String, block: () throws -> Void) throws {
    do {
        try block()
    } catch {
        if let expected, error as? ProbeError != expected { throw error }
        print("PASS: \(label)")
        return
    }
    throw ProbeError.failed(label)
}

@main
struct ExtractionSpike {
    @MainActor
    static func main() async throws {
        _ = NSApplication.shared
        guard CommandLine.arguments.count == 2 else { throw ProbeError.failed("Provide a fixture directory") }
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        func sample(_ name: String) -> URL { root.appending(path: name) }

        let docx = try openArchive(sample("sample.docx"))
        let blocks = try paragraphs(readPart("word/document.xml", from: docx), namespace: word)
        try require(blocks == ["Alpha β", "Second paragraph"], "DOCX paragraph order and Unicode")
        let pptx = try slides(openArchive(sample("sample.pptx")))
        try require(pptx.map(\.part) == ["ppt/slides/slide2.xml", "ppt/slides/slide1.xml"] &&
                    pptx.map(\.text) == ["First slide 🌱", "Second slide"], "PPTX manifest order and internal slide parts")
        let txt = try textSections(sample("sample.txt"))
        let md = try textSections(sample("sample.md"))
        try require(txt == ["Intro 🌱", "Second section"], "Plain UTF-8 text sections")
        try require(md == ["# Intro", "Markdown café"], "Markdown source sections")
        try reject(nil, "Malformed ZIP rejected") { _ = try openArchive(sample("corrupt.pptx")) }
        try reject(nil, "Truncated ZIP rejected") { _ = try openArchive(sample("truncated.docx")) }
        try reject(.oversized, "Oversized source rejected") { _ = try textSections(sample("oversized.txt")) }
        try reject(.oversized, "Expansion budget enforced") { _ = try openArchive(sample("expanded.docx")) }
        try reject(.unsupported, "XML DTD and external entity rejected") {
            try parse(Data("<!DOCTYPE x [<!ENTITY e SYSTEM 'https://invalid.example/'>]><x>&e;</x>".utf8))
        }
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            _ = try boundedData(sample("sample.txt"))
        }
        do {
            try await cancelled.value
            throw ProbeError.failed("Cancelled extraction was not stopped")
        } catch is CancellationError {
            print("PASS: cancelled source read")
        }

        let pdf = sample("sample.pdf")
        let image = sample("image-only.pdf")
        try makePDF(pdf, imageOnly: false)
        try makePDF(image, imageOnly: true)
        guard let document = PDFDocument(url: pdf), let secondPage = document.page(at: 1),
              let raster = PDFDocument(url: image) else { throw ProbeError.malformed }
        try require(document.page(at: 0)?.string == "First PDF page" && secondPage.string == "Second PDF page",
                    "PDFKit page text and order")
        try require(raster.page(at: 0)?.string?.isEmpty != false, "Image-only PDF yields no searchable text")
        let preview = PDFView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        preview.displayMode = .singlePage
        preview.document = document
        preview.go(to: secondPage)
        try require(preview.currentPage == secondPage, "PDFView navigates directly to the second page")

        for url in [pdf, sample("sample.pptx")] {
            let request = QLThumbnailGenerator.Request(
                fileAt: url, size: CGSize(width: 150, height: 100), scale: 1, representationTypes: .thumbnail
            )
            do {
                _ = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
                print("Quick Look thumbnail available: \(url.pathExtension)")
            } catch {
                let reason = error as NSError
                print("Quick Look thumbnail unavailable: \(url.pathExtension) (\(reason.domain) \(reason.code))")
            }
        }
    }
}
