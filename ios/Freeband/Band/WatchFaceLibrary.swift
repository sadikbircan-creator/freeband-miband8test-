import Combine
import CryptoKit
import Foundation

/// One immutable BIN preserved in the on-device watch-face library.
struct WatchFaceLibraryEntry: Codable, Equatable, Identifiable {
    let recordID: UUID
    var id: UUID { recordID }

    /// The ID read from the original BIN. It is never rewritten in the library.
    let originalID: String
    let originalName: String
    let sourceFilename: String
    let storedFilename: String
    let modelProfile: String
    let byteCount: Int
    let sha256: String
    let faceCount: Int
    let previewOffset: Int?
    let previewWidth: Int?
    let previewHeight: Int?
    let importedAt: Date
}

/// Local persistence for original Band 8 BIN files. The JSON index contains metadata only;
/// the exact source bytes live in UUID-named files under Application Support.
@MainActor
final class WatchFaceLibraryStore: ObservableObject {
    enum ImportResult {
        case added(WatchFaceLibraryEntry)
        case duplicate(WatchFaceLibraryEntry)
        case idConflict(WatchFaceLibraryEntry)
    }

    enum Failure: Error, LocalizedError {
        case invalidStoredFilename
        case missingFile
        case checksumMismatch
        case metadataMismatch
        case indexUnavailable

        var errorDescription: String? {
            switch self {
            case .invalidStoredFilename:
                return String(localized: "The saved watch-face file reference is invalid.")
            case .missingFile:
                return String(localized: "The saved watch-face BIN file is missing.")
            case .checksumMismatch:
                return String(localized: "The saved watch-face BIN does not match its SHA-256 checksum.")
            case .metadataMismatch:
                return String(localized: "The saved BIN no longer matches its library metadata.")
            case .indexUnavailable:
                return String(localized: "The watch-face library index could not be read. No new files were imported.")
            }
        }
    }

    @Published private(set) var entries: [WatchFaceLibraryEntry] = []
    @Published private(set) var loadError: String?

    private struct Index: Codable {
        var version: Int
        var entries: [WatchFaceLibraryEntry]
    }

    private let fileManager = FileManager.default
    private let directoryURL: URL
    private let indexURL: URL
    private let profileIdentifier = "xiaomi-smart-band-8"

    init(directoryURL: URL? = nil) {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        self.directoryURL = directoryURL
            ?? support.appendingPathComponent("WatchFaceLibrary", isDirectory: true)
        self.indexURL = self.directoryURL.appendingPathComponent("library.json", isDirectory: false)
        reload()
    }

    /// Reads the index without deleting missing entries or unindexed files.
    /// Recovery is deliberately non-destructive: no automatic orphan cleanup is performed.
    func reload() {
        do {
            try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            guard fileManager.fileExists(atPath: indexURL.path) else {
                entries = []
                loadError = nil
                return
            }
            let data = try Data(contentsOf: indexURL)
            let decoded = try JSONDecoder().decode(Index.self, from: data)
            guard decoded.version == 1 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            entries = decoded.entries.sorted { $0.importedAt > $1.importedAt }
            loadError = nil
        } catch {
            entries = []
            loadError = error.localizedDescription
        }
    }

    /// Adds the exact source bytes. A repeated hash is a duplicate; a different file with an
    /// already-used watch-face ID is a collision and is not added as a second library entry.
    func importFace(
        originalID: String,
        name: String,
        data: Data,
        faceCount: Int,
        sourceFilename: String,
        previewOffset: Int?,
        previewWidth: Int?,
        previewHeight: Int?
    ) throws -> ImportResult {
        guard loadError == nil else { throw Failure.indexUnavailable }
        guard !data.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        let digest = Self.sha256(data)
        if let duplicate = entries.first(where: { $0.sha256 == digest }) {
            return .duplicate(duplicate)
        }
        if let collision = entries.first(where: { $0.originalID == originalID }) {
            return .idConflict(collision)
        }

        let recordID = UUID()
        let storedFilename = "\(recordID.uuidString).bin"
        let fileURL = directoryURL.appendingPathComponent(storedFilename, isDirectory: false)
        try data.write(to: fileURL, options: .atomic)

        do {
            let savedData = try Data(contentsOf: fileURL)
            guard savedData.count == data.count, Self.sha256(savedData) == digest else {
                throw Failure.checksumMismatch
            }

            let entry = WatchFaceLibraryEntry(
                recordID: recordID,
                originalID: originalID,
                originalName: name,
                sourceFilename: sourceFilename,
                storedFilename: storedFilename,
                modelProfile: profileIdentifier,
                byteCount: data.count,
                sha256: digest,
                faceCount: faceCount,
                previewOffset: previewOffset,
                previewWidth: previewWidth,
                previewHeight: previewHeight,
                importedAt: Date()
            )
            var updated = entries
            updated.append(entry)
            updated.sort { $0.importedAt > $1.importedAt }
            try persist(updated)
            entries = updated
            return .added(entry)
        } catch {
            // The source file was newly created by this import attempt. Remove only that file
            // if indexing failed; never touch another library entry or the user's selected BIN.
            try? fileManager.removeItem(at: fileURL)
            throw error
        }
    }

    /// Returns only verified original bytes. Install code must use this path, not a rewritten copy.
    func data(for entry: WatchFaceLibraryEntry) throws -> Data {
        guard entry.modelProfile == profileIdentifier else { throw Failure.metadataMismatch }
        guard isSafeStoredFilename(entry.storedFilename) else {
            throw Failure.invalidStoredFilename
        }
        let url = directoryURL.appendingPathComponent(entry.storedFilename, isDirectory: false)
        guard fileManager.fileExists(atPath: url.path) else { throw Failure.missingFile }
        let data = try Data(contentsOf: url)
        guard data.count == entry.byteCount, Self.sha256(data) == entry.sha256 else {
            throw Failure.checksumMismatch
        }
        return data
    }

    /// Removes one local library entry after explicit user confirmation. This does not mutate
    /// the watch. The index is committed first; a failed file removal is surfaced to the caller.
    func delete(_ entry: WatchFaceLibraryEntry) throws {
        guard let index = entries.firstIndex(where: { $0.recordID == entry.recordID }) else { return }
        var updated = entries
        updated.remove(at: index)
        try persist(updated)
        entries = updated

        guard isSafeStoredFilename(entry.storedFilename) else {
            throw Failure.invalidStoredFilename
        }
        let url = directoryURL.appendingPathComponent(entry.storedFilename, isDirectory: false)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func isSafeStoredFilename(_ filename: String) -> Bool {
        URL(fileURLWithPath: filename).lastPathComponent == filename &&
            filename.hasSuffix(".bin")
    }

    private func persist(_ updated: [WatchFaceLibraryEntry]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(Index(version: 1, entries: updated))
        try data.write(to: indexURL, options: .atomic)
    }
}
