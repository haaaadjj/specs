import Foundation

public struct LibraryFolder: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let parentID: UUID?
    public let name: String
    public let sortOrder: Int64
    public let createdAt: Date
    public let updatedAt: Date

    public init(id: UUID, parentID: UUID?, name: String, sortOrder: Int64, createdAt: Date, updatedAt: Date) {
        self.id = id
        self.parentID = parentID
        self.name = name
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public protocol FolderRepository: Sendable {
    func folders() async throws -> [LibraryFolder]
    func createFolder(named name: String, in parentID: UUID?) async throws -> LibraryFolder
    func renameFolder(_ id: UUID, to name: String) async throws
    func moveFolder(_ id: UUID, to parentID: UUID?) async throws
    func removeEmptyFolder(_ id: UUID) async throws -> LibraryFolder
    func restoreFolder(_ folder: LibraryFolder) async throws
}

public enum LibraryFolderError: LocalizedError, Equatable, Sendable {
    case invalidName, missingFolder, missingParent, cycle, notEmpty, alreadyExists
    case unsupportedSchema, storageUnavailable

    public var errorDescription: String? {
        switch self {
        case .invalidName: "Enter a folder name of 1–120 characters without slashes or control characters."
        case .missingFolder: "That folder is no longer in the library."
        case .missingParent: "The destination folder is no longer in the library."
        case .cycle: "A folder cannot be moved into itself or one of its subfolders."
        case .notEmpty: "Move the folder’s contents elsewhere before deleting it."
        case .alreadyExists: "This folder is already in the library."
        case .unsupportedSchema: "This library was created with a newer version of specs."
        case .storageUnavailable: "The library could not be saved or read. Check that storage is available and try again."
        }
    }

    public static func validatedName(_ input: String) throws -> String {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 120, name != ".", name != "..",
              name.rangeOfCharacter(from: CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\"))) == nil
        else { throw Self.invalidName }
        return name
    }
}
