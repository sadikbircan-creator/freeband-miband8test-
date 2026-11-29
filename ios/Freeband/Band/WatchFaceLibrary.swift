import Combine
import CryptoKit
import Foundation

/// One BIN retained by the local library. When an ID collision is found, the stored BIN itself
/// is rewritten once at import time, so installID is also the ID physically present in the file.
struct WatchFaceLibraryEntry: Codable, Equatable, Identifiable {
    let recordID: UUID
    var id: UUID { recordID }

    /// ID found in the file selected by the user, retained as provenance only.
    let originalID: String
    /// Non-nil when the library had to assign a unique ID. The stored BIN already contains it.
    var assignedID: String?
    var installID: String { assignedID ?? originalID }

    let originalName: String
    let sourceFilename: String
    let storedFilename: String
    let modelProfile: String
    var byteCount: Int
    var sha256: String
    let faceCount: Int
    let previewOffset: Int?
    let previewWidth: Int?
    let previewHeight: Int?
    let importedAt: Date
}

/// Persistent storage for BIN files. Library-to-band associations intentionally do NOT live here:
/// they belong to the current in-memory app session and are forgotten on disconnect or deletion.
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
    private static let binSignature: [UInt8] = [0x5A, 0xA5, 0x34, 0x12]
    private static let idRange = 0x28..<0x68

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
            // Migrate entries created by the older implementation: it stored the original BIN and
            // only patched an in-memory upload copy. The new contract stores the assigned ID in BIN.
            var migrated = decoded.entries
            var didMigrate = false
            for index in migrated.indices {
                guard let assignedID = migrated[index].assignedID else { continue }
                let filename = migrated[index].storedFilename
                guard Self.isSafeStoredFilename(filename) else { throw Failure.invalidStoredFilename }
                let url = directoryURL.appendingPathComponent(filename, isDirectory: false)
                guard fileManager.fileExists(atPath: url.path) else { throw Failure.missingFile }
                let stored = try Data(contentsOf: url)
                let storedID = Self.readHeaderID(stored)
                let storedDigest = Self.sha256(stored)
                if storedID == migrated[index].originalID {
                    // Verify the old source bytes before changing the file ID.
                    guard stored.count == migrated[index].byteCount,
                          storedDigest == migrated[index].sha256 else {
                        throw Failure.checksumMismatch
                    }
                    let rewritten = try Self.replacingID(in: stored, with: assignedID)
                    try rewritten.write(to: url, options: .atomic)
                    migrated[index].byteCount = rewritten.count
                    migrated[index].sha256 = Self.sha256(rewritten)
                    didMigrate = true
                } else if storedID == assignedID {
                    // Normal new-format file: retain strict checksum validation. If the old app
                    // crashed after patching the BIN but before persisting its index, recover only
                    // when reversing that ID patch recreates the exact old SHA-256.
                    if stored.count == migrated[index].byteCount,
                       storedDigest == migrated[index].sha256 {
                        continue
                    }
                    let reconstructedSource = try Self.replacingID(
                        in: stored,
                        with: migrated[index].originalID
                    )
                    guard reconstructedSource.count == migrated[index].byteCount,
                          Self.sha256(reconstructedSource) == migrated[index].sha256 else {
                        throw Failure.checksumMismatch
                    }
                    migrated[index].byteCount = stored.count
                    migrated[index].sha256 = storedDigest
                    didMigrate = true
                } else {
                    throw Failure.metadataMismatch
                }
            }
            if didMigrate || migrated != decoded.entries {
                try persist(migrated)
            }
            entries = migrated.sorted { $0.importedAt > $1.importedAt }
            loadError = nil
        } catch {
            entries = []
            loadError = error.localizedDescription
        }
    }

    /// Reports an ID collision before import without changing the library. Exact content
    /// duplicates are excluded because they reuse the existing record rather than creating a new ID.
    func hasIDCollision(
        originalID: String,
        data incomingData: Data,
        occupiedIDs: Set<String> = []
    ) -> Bool {
        guard Self.readHeaderID(incomingData) == originalID else { return true }
        let fingerprint = Self.contentFingerprint(incomingData)
        let isDuplicate = entries.contains { entry in
            guard let existing = try? data(for: entry) else { return false }
            return Self.contentFingerprint(existing) == fingerprint
        }
        guard !isDuplicate else { return false }
        return occupiedIDs.contains(originalID) || entries.contains { $0.installID == originalID }
    }

    /// Exact content duplicates reuse the existing library item. Otherwise any ID occupied by
    /// either the current band inventory or another library entry is replaced in the stored BIN
    /// before it is written to disk. The ID on disk and the ID sent to the band are always equal.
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
        guard !data.isEmpty, Self.readHeaderID(data) == originalID else { throw Failure.metadataMismatch }
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        let incomingFingerprint = Self.contentFingerprint(data)
        if let duplicate = entries.first(where: {
            guard let existing = try? self.data(for: $0) else { return false }
            return Self.contentFingerprint(existing) == incomingFingerprint
        }) {
            return .duplicate(duplicate)
        }

        let usedIDs = Set(entries.map(\.installID)).union(occupiedIDs)
        let assignedID: String?
        if usedIDs.contains(originalID) {
            guard let generated = Self.uniqueNumericID(excluding: usedIDs.union([originalID])) else {
                throw Failure.invalidAssignedID
            }
            assignedID = generated
        } else {
            assignedID = nil
        }

        let finalID = assignedID ?? originalID
        let storedData = assignedID == nil ? data : try Self.replacingID(in: data, with: finalID)
        let digest = Self.sha256(storedData)
        let recordID = UUID()
        let storedFilename = "\(recordID.uuidString).bin"
        let fileURL = directoryURL.appendingPathComponent(storedFilename, isDirectory: false)
        try storedData.write(to: fileURL, options: .atomic)

        do {
            let savedData = try Data(contentsOf: fileURL)
            guard savedData == storedData,
                  Self.readHeaderID(savedData) == finalID,
                  Self.sha256(savedData) == digest else { throw Failure.checksumMismatch }
            let entry = WatchFaceLibraryEntry(
                recordID: recordID,
                originalID: originalID,
                assignedID: assignedID,
                originalName: name,
                sourceFilename: sourceFilename,
                storedFilename: storedFilename,
                modelProfile: profileIdentifier,
                byteCount: storedData.count,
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
            try? fileManager.removeItem(at: fileURL)
            throw error
        }
    }

    /// Returns the verified BIN exactly as it is stored in the library. Its header already has
    /// installID; no ID patching happens during upload.
    func data(for entry: WatchFaceLibraryEntry) throws -> Data {
        guard entry.modelProfile == profileIdentifier else { throw Failure.metadataMismatch }
        guard Self.isSafeStoredFilename(entry.storedFilename) else { throw Failure.invalidStoredFilename }
        let url = directoryURL.appendingPathComponent(entry.storedFilename, isDirectory: false)
        guard fileManager.fileExists(atPath: url.path) else { throw Failure.missingFile }
        let data = try Data(contentsOf: url)
        guard data.count == entry.byteCount,
              Self.sha256(data) == entry.sha256,
              Self.readHeaderID(data) == entry.installID else {
            throw Failure.checksumMismatch
        }
        return data
    }

    func installData(for entry: WatchFaceLibraryEntry) throws -> Data {
        try data(for: entry)
    }

    /// Used only to repair legacy items or resolve an on-band collision found after import.
    /// Rewrites the library file itself so the index ID, stored BIN ID and upload ID remain equal.
    @discardableResult
    func assignUniqueInstallID(
        for entry: WatchFaceLibraryEntry,
        excluding occupiedIDs: Set<String>
    ) throws -> WatchFaceLibraryEntry {
        guard let currentIndex = entries.firstIndex(where: { $0.recordID == entry.recordID }) else {
            throw Failure.metadataMismatch
        }
        let current = entries[currentIndex]
        let otherLibraryIDs = Set(entries.enumerated().filter { $0.offset != currentIndex }.map { $0.element.installID })
        let usedIDs = otherLibraryIDs.union(occupiedIDs).union([current.originalID, current.installID])
        guard let newID = Self.uniqueNumericID(excluding: usedIDs) else { throw Failure.invalidAssignedID }

        let source = try data(for: current)
        let rewritten = try Self.replacingID(in: source, with: newID)
        let url = directoryURL.appendingPathComponent(current.storedFilename, isDirectory: false)
        try rewritten.write(to: url, options: .atomic)

        var updated = entries
        updated[currentIndex].assignedID = newID == current.originalID ? nil : newID
        updated[currentIndex].byteCount = rewritten.count
        updated[currentIndex].sha256 = Self.sha256(rewritten)
        do {
            try persist(updated)
            entries = updated
            return updated[currentIndex]
        } catch {
            // Restore the previous verified file if the index could not be committed.
            try? source.write(to: url, options: .atomic)
            throw error
        }
    }

    func delete(_ entry: WatchFaceLibraryEntry) throws {
        guard let index = entries.firstIndex(where: { $0.recordID == entry.recordID }) else { return }
        let url = directoryURL.appendingPathComponent(entry.storedFilename, isDirectory: false)
        var updated = entries
        updated.remove(at: index)
        try persist(updated)
        entries = updated
        guard Self.isSafeStoredFilename(entry.storedFilename) else { throw Failure.invalidStoredFilename }
        if fileManager.fileExists(atPath: url.path) { try fileManager.removeItem(at: url) }
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Content equality intentionally ignores only the fixed-width ID field. This is useful for
    /// de-duplicating BINs that differ solely because a previous import assigned a new ID.
    static func contentFingerprint(_ data: Data) -> String {
        guard data.count >= idRange.upperBound,
              Array(data.prefix(4)) == binSignature else { return sha256(data) }
        var normalized = data
        normalized.replaceSubrange(idRange, with: repeatElement(UInt8(0), count: idRange.count))
        return sha256(normalized)
    }

    private static func replacingID(in data: Data, with id: String) throws -> Data {
        let idBytes = Array(id.utf8)
        guard data.count >= idRange.upperBound,
              Array(data.prefix(4)) == binSignature,
              !idBytes.isEmpty,
              idBytes.count < idRange.count,
              idBytes.allSatisfy({ $0 >= 48 && $0 <= 57 }) else {
            throw Failure.invalidAssignedID
        }
        var rewritten = data
        rewritten.replaceSubrange(
            idRange,
            with: idBytes + Array(repeating: 0, count: idRange.count - idBytes.count)
        )
        return rewritten
    }

    private static func readHeaderID(_ data: Data) -> String? {
        guard data.count >= idRange.upperBound,
              Array(data.prefix(4)) == binSignature else { return nil }
        let field = data[idRange]
        let end = field.firstIndex(of: 0) ?? field.endIndex
        guard end > field.startIndex else { return nil }
        return String(data: field[..<end], encoding: .utf8)
    }

    private static func uniqueNumericID(excluding used: Set<String>) -> String? {
        for _ in 0..<512 {
            let candidate = String(format: "%010u", UInt32.random(in: 1_000_000_000...4_294_967_295))
            if !used.contains(candidate) { return candidate }
        }
        return nil
    }

    private static func isSafeStoredFilename(_ filename: String) -> Bool {
        URL(fileURLWithPath: filename).lastPathComponent == filename && filename.hasSuffix(".bin")
    }

    private func persist(_ updated: [WatchFaceLibraryEntry]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(Index(version: 1, entries: updated)).write(to: indexURL, options: .atomic)
    }
}


/// A verified relationship between one library record and one face ID on a saved band.
struct WatchFaceLibraryAssociation: Codable, Equatable, Identifiable {
    let bandID: UUID
    let faceID: String
    let recordID: UUID

    var id: String { "\(bandID.uuidString):\(faceID)" }
}

/// Persists verified watch-face links independently from the BIN library index.
@MainActor
final class WatchFaceAssociationStore: ObservableObject {
    static let shared = WatchFaceAssociationStore()

    enum Failure: Error, LocalizedError {
        case indexUnavailable

        var errorDescription: String? {
            String(localized: "Saved watch-face links could not be read. Existing links were left untouched.")
        }
    }

    @Published private(set) var associations: [WatchFaceLibraryAssociation] = []
    @Published private(set) var loadError: String?

    private struct Index: Codable {
        var version: Int
        var associations: [WatchFaceLibraryAssociation]
    }

    private let directoryURL: URL
    private let indexURL: URL
    private let fileManager = FileManager.default

    init(directoryURL: URL? = nil) {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        self.directoryURL = directoryURL
            ?? support.appendingPathComponent("WatchFaceLibrary", isDirectory: true)
        self.indexURL = self.directoryURL.appendingPathComponent("associations.json", isDirectory: false)
        reload()
    }

    func reload() {
        do {
            try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            guard fileManager.fileExists(atPath: indexURL.path) else {
                associations = []
                loadError = nil
                return
            }
            let decoded = try JSONDecoder().decode(Index.self, from: Data(contentsOf: indexURL))
            guard decoded.version == 1 else { throw CocoaError(.fileReadCorruptFile) }
            associations = Self.sorted(decoded.associations)
            loadError = nil
        } catch {
            associations = []
            loadError = error.localizedDescription
        }
    }

    /// Returns the saved face-ID to library-record mapping for one app-managed band.
    func records(for bandID: UUID) -> [String: UUID] {
        var result: [String: UUID] = [:]
        for association in associations where association.bandID == bandID {
            result[association.faceID] = association.recordID
        }
        return result
    }

    /// A link is recorded only after a successful install and a confirmed inventory result.
    func associate(bandID: UUID, faceID: String, recordID: UUID) throws {
        var updated = associations.filter {
            !($0.bandID == bandID && $0.faceID == faceID)
        }
        updated.append(WatchFaceLibraryAssociation(
            bandID: bandID,
            faceID: faceID,
            recordID: recordID
        ))
        try persist(updated)
    }

    /// A successful fresh inventory is authoritative; failed reads never call this method.
    func reconcile(bandID: UUID, installedFaceIDs: Set<String>) throws {
        let updated = associations.filter {
            $0.bandID != bandID || installedFaceIDs.contains($0.faceID)
        }
        guard updated.count != associations.count else { return }
        try persist(updated)
    }

    func removeAssociation(bandID: UUID, faceID: String) throws {
        let updated = associations.filter {
            !($0.bandID == bandID && $0.faceID == faceID)
        }
        guard updated.count != associations.count else { return }
        try persist(updated)
    }

    /// Removing a BIN from the local library invalidates its links on every saved band.
    func removeLibraryRecord(recordID: UUID) throws {
        let updated = associations.filter { $0.recordID != recordID }
        guard updated.count != associations.count else { return }
        try persist(updated)
    }

    /// Removing a saved band from Freeband invalidates all links owned by that band record.
    func removeBand(bandID: UUID) throws {
        let updated = associations.filter { $0.bandID != bandID }
        guard updated.count != associations.count else { return }
        try persist(updated)
    }

    /// Preserve relationships when Freeband folds duplicate saved-band records together.
    func moveAssociations(from sourceBandID: UUID, to destinationBandID: UUID) throws {
        guard sourceBandID != destinationBandID else { return }
        let moving = associations.filter { $0.bandID == sourceBandID }
        guard !moving.isEmpty else { return }

        var byFaceID: [String: WatchFaceLibraryAssociation] = [:]
        for association in associations where association.bandID == destinationBandID {
            byFaceID[association.faceID] = association
        }
        for association in moving where byFaceID[association.faceID] == nil {
            byFaceID[association.faceID] = WatchFaceLibraryAssociation(
                bandID: destinationBandID,
                faceID: association.faceID,
                recordID: association.recordID
            )
        }

        var updated = associations.filter {
            $0.bandID != sourceBandID && $0.bandID != destinationBandID
        }
        updated.append(contentsOf: byFaceID.values)
        try persist(updated)
    }

    private func persist(_ updated: [WatchFaceLibraryAssociation]) throws {
        guard loadError == nil else { throw Failure.indexUnavailable }
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(Index(version: 1, associations: Self.sorted(updated)))
            .write(to: indexURL, options: .atomic)
        associations = Self.sorted(updated)
        loadError = nil
    }

    private static func sorted(
        _ items: [WatchFaceLibraryAssociation]
    ) -> [WatchFaceLibraryAssociation] {
        items.sorted {
            if $0.bandID.uuidString != $1.bandID.uuidString {
                return $0.bandID.uuidString < $1.bandID.uuidString
            }
            return $0.faceID < $1.faceID
        }
    }
}
