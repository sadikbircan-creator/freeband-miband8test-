import Combine
import CryptoKit
import Foundation

/// One immutable source BIN in the on-device watch-face library.
struct WatchFaceLibraryEntry: Codable, Equatable, Identifiable {
    let recordID: UUID
    var id: UUID { recordID }
    let originalID: String
    /// A unique ID assigned only when the source ID collides with another library/watch entry.
    /// The source BIN remains byte-for-byte unchanged; this ID is applied to an install copy.
    var assignedID: String?
    var installID: String { assignedID ?? originalID }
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

    /// Last BIN content (excluding the ID header) successfully installed by Freeband for this ID.
    /// The band inventory does not expose a checksum; this is local install history, not a live
    /// proof that another app has not subsequently replaced the face.
    var confirmedInstalledID: String?
    var confirmedInstalledFingerprint: String?
    var confirmedInstalledAt: Date?
}

/// Local persistence for original BIN files. The index stores metadata only.
@MainActor
final class WatchFaceLibraryStore: ObservableObject {
    enum ImportResult {
        case added(WatchFaceLibraryEntry)
        case duplicate(WatchFaceLibraryEntry)
        /// Kept for source compatibility with older call sites; imports now resolve collisions.
        case idConflict(WatchFaceLibraryEntry)
    }

    enum Failure: Error, LocalizedError {
        case invalidStoredFilename
        case missingFile
        case checksumMismatch
        case metadataMismatch
        case indexUnavailable
        case invalidAssignedID

        var errorDescription: String? {
            switch self {
            case .invalidStoredFilename: return String(localized: "The saved watch-face file reference is invalid.")
            case .missingFile: return String(localized: "The saved watch-face BIN file is missing.")
            case .checksumMismatch: return String(localized: "The saved watch-face BIN does not match its SHA-256 checksum.")
            case .metadataMismatch: return String(localized: "The saved BIN no longer matches its library metadata.")
            case .indexUnavailable: return String(localized: "The watch-face library index could not be read. No new files were imported.")
            case .invalidAssignedID: return String(localized: "A safe replacement watch-face ID could not be created.")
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
        self.directoryURL = directoryURL ?? support.appendingPathComponent("WatchFaceLibrary", isDirectory: true)
        self.indexURL = self.directoryURL.appendingPathComponent("library.json", isDirectory: false)
        reload()
    }

    func reload() {
        do {
            try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            guard fileManager.fileExists(atPath: indexURL.path) else {
                entries = []
                loadError = nil
                return
            }
            let decoded = try JSONDecoder().decode(Index.self, from: Data(contentsOf: indexURL))
            guard decoded.version == 1 else { throw CocoaError(.fileReadCorruptFile) }
            entries = decoded.entries.sorted { $0.importedAt > $1.importedAt }
            loadError = nil
        } catch {
            entries = []
            loadError = error.localizedDescription
        }
    }

    /// Exact byte duplicates reuse the existing record. ID collisions receive a fresh numeric
    /// ID that is checked against both the local library and the currently installed inventory.
    func importFace(
        originalID: String,
        name: String,
        data: Data,
        faceCount: Int,
        sourceFilename: String,
        previewOffset: Int?,
        previewWidth: Int?,
        previewHeight: Int?,
        occupiedIDs: Set<String> = []
    ) throws -> ImportResult {
        guard loadError == nil else { throw Failure.indexUnavailable }
        guard !data.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        let digest = Self.sha256(data)
        if let duplicate = entries.first(where: { $0.sha256 == digest }) { return .duplicate(duplicate) }

        // A face already installed by Freeband can be compared with its locally retained BIN.
        // The ID field is excluded from this fingerprint so a BIN whose only difference is its
        // assigned ID still matches the known installed content. We cannot make this claim for
        // faces installed by Mi Fitness or another app because the band does not return their BIN.
        let incomingFingerprint = Self.contentFingerprint(data)
        if let sameKnownFace = entries.first(where: {
            let sharesID = $0.originalID == originalID || $0.installID == originalID ||
                $0.confirmedInstalledID == originalID
            return sharesID && $0.confirmedInstalledFingerprint == incomingFingerprint
        }) {
            return .duplicate(sameKnownFace)
        }
        if let sameLocalFace = entries.first(where: {
            guard $0.originalID == originalID || $0.installID == originalID else { return false }
            guard let existingData = try? self.data(for: $0) else { return false }
            return Self.contentFingerprint(existingData) == incomingFingerprint
        }) {
            return .duplicate(sameLocalFace)
        }

        let usedIDs = Set(entries.flatMap { [$0.originalID, $0.installID] }).union(occupiedIDs)
        let assignedID: String?
        if usedIDs.contains(originalID) {
            guard let generated = Self.uniqueNumericID(excluding: usedIDs.union([originalID])) else {
                throw Failure.invalidAssignedID
            }
            assignedID = generated
        } else {
            assignedID = nil
        }

        let recordID = UUID()
        let storedFilename = "\(recordID.uuidString).bin"
        let fileURL = directoryURL.appendingPathComponent(storedFilename, isDirectory: false)
        try data.write(to: fileURL, options: .atomic)

        do {
            let savedData = try Data(contentsOf: fileURL)
            guard savedData.count == data.count, Self.sha256(savedData) == digest else { throw Failure.checksumMismatch }
            let entry = WatchFaceLibraryEntry(
                recordID: recordID, originalID: originalID, assignedID: assignedID,
                originalName: name, sourceFilename: sourceFilename, storedFilename: storedFilename,
                modelProfile: profileIdentifier, byteCount: data.count, sha256: digest,
                faceCount: faceCount, previewOffset: previewOffset, previewWidth: previewWidth,
                previewHeight: previewHeight, importedAt: Date(),
                confirmedInstalledID: nil, confirmedInstalledFingerprint: nil, confirmedInstalledAt: nil
            )
            var updated = entries
            updated.append(entry)
            updated.sort { $0.importedAt > $1.importedAt }
            try persist(updated)
            entries = updated
            return .added(entry)
        } catch {
            try? fileManager.removeItem(at: fileURL)
            throw error
        }
    }

    /// Returns the verified, byte-for-byte original source BIN.
    func data(for entry: WatchFaceLibraryEntry) throws -> Data {
        guard entry.modelProfile == profileIdentifier else { throw Failure.metadataMismatch }
        guard isSafeStoredFilename(entry.storedFilename) else { throw Failure.invalidStoredFilename }
        let url = directoryURL.appendingPathComponent(entry.storedFilename, isDirectory: false)
        guard fileManager.fileExists(atPath: url.path) else { throw Failure.missingFile }
        let data = try Data(contentsOf: url)
        guard data.count == entry.byteCount, Self.sha256(data) == entry.sha256 else { throw Failure.checksumMismatch }
        return data
    }

    /// Creates a temporary in-memory install copy when a collision-assigned ID is required.
    /// Only the fixed-width ID header is changed; the library's original file is never rewritten.
    func installData(for entry: WatchFaceLibraryEntry) throws -> Data {
        var data = try data(for: entry)
        guard entry.installID == entry.originalID else {
            let idBytes = Array(entry.installID.utf8)
            guard !idBytes.isEmpty, idBytes.count < 0x40, idBytes.allSatisfy({ $0 >= 48 && $0 <= 57 }),
                  data.count >= 0x68,
                  Array(data[0..<4]) == [0x5A, 0xA5, 0x34, 0x12] else {
                throw Failure.invalidAssignedID
            }
            data.replaceSubrange(0x28..<0x68, with: idBytes + Array(repeating: 0, count: 0x40 - idBytes.count))
        }
        return data
    }

    /// Records a successful installation only after the band confirms the uploaded ID is
    /// active in a refreshed inventory. The fingerprint is calculated from the immutable source.
    func markInstalled(_ entry: WatchFaceLibraryEntry, installedID: String) throws {
        guard installedID == entry.installID,
              let index = entries.firstIndex(where: { $0.recordID == entry.recordID }) else {
            throw Failure.metadataMismatch
        }
        let original = try data(for: entry)
        var updated = entries
        updated[index].confirmedInstalledID = installedID
        updated[index].confirmedInstalledFingerprint = Self.contentFingerprint(original)
        updated[index].confirmedInstalledAt = Date()
        try persist(updated)
        entries = updated
    }

    /// True only when the currently listed ID matches a BIN previously installed successfully
    /// through Freeband and the local source still has the same normalized content fingerprint.
    func isConfirmedInstalled(_ entry: WatchFaceLibraryEntry, installedID: String) -> Bool {
        guard entry.confirmedInstalledID == installedID,
              let savedFingerprint = entry.confirmedInstalledFingerprint,
              let source = try? data(for: entry) else { return false }
        return savedFingerprint == Self.contentFingerprint(source)
    }

    /// Assigns another safe ID to an existing library entry when an older record collides
    /// with a face already on the band. The stored BIN bytes and original ID stay unchanged.
    @discardableResult
    func assignUniqueInstallID(
        for entry: WatchFaceLibraryEntry,
        excluding occupiedIDs: Set<String>
    ) throws -> WatchFaceLibraryEntry {
        guard let index = entries.firstIndex(where: { $0.recordID == entry.recordID }) else {
            throw Failure.metadataMismatch
        }
        let usedByLibrary = Set(entries.flatMap { [$0.originalID, $0.installID] })
        guard let newID = Self.uniqueNumericID(excluding: usedByLibrary.union(occupiedIDs)) else {
            throw Failure.invalidAssignedID
        }
        var updated = entries
        updated[index].assignedID = newID
        updated[index].confirmedInstalledID = nil
        updated[index].confirmedInstalledFingerprint = nil
        updated[index].confirmedInstalledAt = nil
        try persist(updated)
        entries = updated
        return updated[index]
    }

    /// Normalizes only the fixed-width decimal face-ID header before hashing. All face resources,
    /// image data, layouts and metadata remain part of the fingerprint.
    static func contentFingerprint(_ data: Data) -> String {
        var normalized = data
        if data.count >= 0x68, Array(data.prefix(4)) == [0x5A, 0xA5, 0x34, 0x12] {
            normalized.replaceSubrange(0x28..<0x68, with: repeatElement(UInt8(0), count: 0x40))
        }
        return sha256(normalized)
    }

    func delete(_ entry: WatchFaceLibraryEntry) throws {
        guard let index = entries.firstIndex(where: { $0.recordID == entry.recordID }) else { return }
        var updated = entries
        updated.remove(at: index)
        try persist(updated)
        entries = updated
        guard isSafeStoredFilename(entry.storedFilename) else { throw Failure.invalidStoredFilename }
        let url = directoryURL.appendingPathComponent(entry.storedFilename, isDirectory: false)
        if fileManager.fileExists(atPath: url.path) { try fileManager.removeItem(at: url) }
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func uniqueNumericID(excluding used: Set<String>) -> String? {
        // Xiaomi's header accepts a decimal string; use a 10-digit value and check every
        // candidate instead of assuming randomness alone prevents collisions.
        for _ in 0..<256 {
            let candidate = String(format: "%010u", UInt32.random(in: 1_000_000_000...4_294_967_295))
            if !used.contains(candidate) { return candidate }
        }
        return nil
    }

    private func isSafeStoredFilename(_ filename: String) -> Bool {
        URL(fileURLWithPath: filename).lastPathComponent == filename && filename.hasSuffix(".bin")
    }

    private func persist(_ updated: [WatchFaceLibraryEntry]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(Index(version: 1, entries: updated)).write(to: indexURL, options: .atomic)
    }
}
