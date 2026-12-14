import Foundation

public enum ManagedDocumentType: String, Sendable {
    case pdf, pptx, docx, txt, md
}

public struct ManagedSource: Identifiable, Equatable, Sendable {
    public enum Availability: String, Sendable { case imported, missing }

    public let id: UUID
    public let folderID: UUID
    public let originalName: String
    public let type: ManagedDocumentType
    public let contentHash: String
    public let byteCount: Int64
    public let importedAt: Date
    public let availability: Availability

    public init(id: UUID, folderID: UUID, originalName: String, type: ManagedDocumentType, contentHash: String,
                byteCount: Int64, importedAt: Date, availability: Availability) {
        self.id = id
        self.folderID = folderID
        self.originalName = originalName
        self.type = type
        self.contentHash = contentHash
        self.byteCount = byteCount
        self.importedAt = importedAt
        self.availability = availability
    }
}

public enum DuplicateImportChoice: Sendable {
    case ask, reuse(UUID), importAgain
}

public enum ManagedImportOutcome: Equatable, Sendable {
    case imported(ManagedSource), duplicate(ManagedSource), reused(ManagedSource)
}

public enum ManagedImportError: LocalizedError, Equatable, Sendable {
    case unsupportedType, invalidSource, unsafeArchive, malformedDocument, inputTooLarge, archiveTooLarge
    case sourceUnavailable, missingFolder, duplicateUnavailable, storageUnavailable, unsupportedSchema

    public var errorDescription: String? {
        switch self {
        case .unsupportedType: "Choose a PDF, PPTX, DOCX, TXT, or Markdown file."
        case .invalidSource: "Choose an original file instead of a folder, alias, or symbolic link."
        case .unsafeArchive: "The Office file contains unsupported or unsafe archive entries."
        case .malformedDocument: "The document is unreadable, malformed, or uses an unsupported encoding."
        case .inputTooLarge: "The selected file exceeds the import size limit."
        case .archiveTooLarge: "The Office file exceeds the archive expansion or entry limit."
        case .sourceUnavailable: "The selected file could not be read. Check its permissions and try again."
        case .missingFolder: "The destination folder is no longer available."
        case .duplicateUnavailable: "The matching managed copy is no longer available. Choose Import Again to create a new copy."
        case .storageUnavailable: "The managed library could not be updated. Check available storage and try again."
        case .unsupportedSchema: "This library was created with a newer version of specs."
        }
    }
}
