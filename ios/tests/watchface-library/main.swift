import Foundation

@main
@MainActor
struct WatchFaceLibraryTests {
    static func makeBIN(id: String, marker: UInt8) -> Data {
        var data = Data(repeating: 0, count: 0xA8)
        data.replaceSubrange(0..<4, with: [0x5A, 0xA5, 0x34, 0x12])
        data[0x1C] = 2
        data[0x1D] = 0
        let idBytes = Array(id.utf8)
        data.replaceSubrange(0x28..<(0x28 + 0x40), with: idBytes + Array(repeating: 0, count: 0x40 - idBytes.count))
        data[0xA7] = marker
        return data
    }

    static func main() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("WatchFaceLibraryTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let original = makeBIN(id: "123456", marker: 0x30)
        let store = WatchFaceLibraryStore(directoryURL: root)
        let first = try store.importFace(
            originalID: "123456", name: "Example", data: original, faceCount: 2,
            sourceFilename: "example.bin", previewOffset: nil, previewWidth: nil, previewHeight: nil
        )
        guard case .added(let added) = first else { fatalError("Expected first BIN to be added") }
        precondition(added.installID == "123456")
        let firstRead = try store.data(for: added)
        precondition(firstRead == original)
        precondition(added.byteCount == original.count)
        precondition(added.sha256 == WatchFaceLibraryStore.sha256(original))
        precondition(added.modelProfile == "xiaomi-smart-band-8")
        try store.markInstalled(added, installedID: added.installID)
        precondition(store.isConfirmedInstalled(added, installedID: added.installID))

        let duplicate = try store.importFace(
            originalID: "123456", name: "Example", data: original, faceCount: 2,
            sourceFilename: "example-copy.bin", previewOffset: nil, previewWidth: nil, previewHeight: nil
        )
        guard case .duplicate(let duplicateEntry) = duplicate else { fatalError("Expected exact duplicate") }
        precondition(duplicateEntry.recordID == added.recordID)
        precondition(store.entries.count == 1)

        // A different BIN with an ID already used in the library is retained as a second entry
        // and receives a unique decimal ID for installation.
        let changed = makeBIN(id: "123456", marker: 0x31)
        let collision = try store.importFace(
            originalID: "123456", name: "Different face", data: changed, faceCount: 2,
            sourceFilename: "different.bin", previewOffset: nil, previewWidth: nil, previewHeight: nil
        )
        guard case .added(let collisionEntry) = collision else { fatalError("ID collision should be added with a new ID") }
        precondition(collisionEntry.originalID == "123456")
        precondition(collisionEntry.installID != "123456")
        precondition(collisionEntry.installID.allSatisfy(\.isNumber))
        precondition(collisionEntry.installID != added.installID)

        let sourceBytes = try store.data(for: collisionEntry)
        precondition(sourceBytes == changed, "The original source BIN must remain byte-for-byte unchanged")
        let installBytes = try store.installData(for: collisionEntry)
        let installedIDBytes = installBytes.subdata(in: 0x28..<0x28 + collisionEntry.installID.utf8.count)
        precondition(String(data: installedIDBytes, encoding: .ascii) == collisionEntry.installID)
        precondition(installBytes[0xA7] == changed[0xA7], "Only the ID header may change in the install copy")
        let sourceAfterInstallCopy = try store.data(for: collisionEntry)
        precondition(sourceAfterInstallCopy == changed, "Creating an install copy must not mutate the saved original")

        // After Freeband confirms installation, a BIN with the same face content and the assigned
        // on-band ID must resolve to the existing library record, not create another random ID.
        try store.markInstalled(collisionEntry, installedID: collisionEntry.installID)
        let sameFaceWithInstalledID = makeBIN(id: collisionEntry.installID, marker: 0x31)
        precondition(
            WatchFaceLibraryStore.contentFingerprint(sameFaceWithInstalledID) ==
                WatchFaceLibraryStore.contentFingerprint(changed),
            "The content fingerprint must ignore the fixed-width ID field only"
        )
        let knownInstalled = try store.importFace(
            originalID: collisionEntry.installID, name: "Different file name",
            data: sameFaceWithInstalledID, faceCount: 2,
            sourceFilename: "same-content-new-id.bin", previewOffset: nil, previewWidth: nil,
            previewHeight: nil, occupiedIDs: [collisionEntry.installID]
        )
        guard case .duplicate(let knownEntry) = knownInstalled else {
            fatalError("A known identical installed face should reuse its library record")
        }
        precondition(knownEntry.recordID == collisionEntry.recordID)
        precondition(store.isConfirmedInstalled(knownEntry, installedID: collisionEntry.installID))

        // A collision with the watch's current inventory is also resolved.
        let third = makeBIN(id: "777", marker: 0x32)
        let withInstalledCollision = try store.importFace(
            originalID: "777", name: "Installed ID collision", data: third, faceCount: 2,
            sourceFilename: "installed-collision.bin", previewOffset: nil, previewWidth: nil,
            previewHeight: nil, occupiedIDs: ["777"]
        )
        guard case .added(let thirdEntry) = withInstalledCollision else { fatalError("Installed ID collision should be added") }
        precondition(thirdEntry.installID != "777")
        precondition(thirdEntry.installID != collisionEntry.installID)

        let reloaded = WatchFaceLibraryStore(directoryURL: root)
        precondition(reloaded.entries.count == 3, "The JSON index did not persist all entries")
        let reloadedFirst = try reloaded.data(for: added)
        let reloadedCollision = try reloaded.data(for: collisionEntry)
        precondition(reloadedFirst == original)
        precondition(reloadedCollision == changed)

        let storedURL = root.appendingPathComponent(added.storedFilename)
        try Data([0xFF]).write(to: storedURL, options: .atomic)
        do {
            _ = try reloaded.data(for: added)
            fatalError("Expected checksum verification to reject modified bytes")
        } catch WatchFaceLibraryStore.Failure.checksumMismatch {
            // Expected: a modified local file must never be installed.
        }

        try reloaded.delete(added)
        precondition(reloaded.entries.count == 2)

        let corruptRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("WatchFaceLibraryCorrupt-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: corruptRoot) }
        try FileManager.default.createDirectory(at: corruptRoot, withIntermediateDirectories: true)
        let corruptIndex = corruptRoot.appendingPathComponent("library.json")
        let corruptBytes = Data("{not-json".utf8)
        try corruptBytes.write(to: corruptIndex, options: .atomic)
        let corruptStore = WatchFaceLibraryStore(directoryURL: corruptRoot)
        precondition(corruptStore.loadError != nil)
        do {
            _ = try corruptStore.importFace(
                originalID: "999", name: "Must not overwrite index", data: original, faceCount: 2,
                sourceFilename: "do-not-import.bin", previewOffset: nil, previewWidth: nil, previewHeight: nil
            )
            fatalError("A corrupt index must block imports")
        } catch WatchFaceLibraryStore.Failure.indexUnavailable {
            // Expected: do not overwrite a damaged metadata index.
        }
        let preservedIndex = try Data(contentsOf: corruptIndex)
        precondition(preservedIndex == corruptBytes)
        print("PASS watch-face library: persistence, exact duplicate, library/device ID collision remapping, immutable source BIN, install-copy ID patch, checksum and corrupt-index protection")
    }
}
