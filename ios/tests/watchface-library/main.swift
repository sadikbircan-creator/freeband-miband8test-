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

    static func headerID(_ data: Data) -> String {
        let field = data.subdata(in: 0x28..<0x68)
        let bytes = [UInt8](field)
        let end = bytes.firstIndex(of: 0) ?? bytes.count
        return String(decoding: bytes[..<end], as: UTF8.self)
    }

    static func main() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("WatchFaceLibraryTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let original = makeBIN(id: "123456", marker: 0x30)
        let store = WatchFaceLibraryStore(directoryURL: root)
        precondition(!store.hasIDCollision(originalID: "123456", data: original))

        // A free source ID is retained in the BIN and in the library entry.
        let first = try store.importFace(
            originalID: "123456", name: "Example", data: original, faceCount: 2,
            sourceFilename: "example.bin", previewOffset: nil, previewWidth: nil, previewHeight: nil
        )
        guard case .added(let added) = first else { fatalError("Expected first BIN to be added") }
        let firstBytes = try store.data(for: added)
        precondition(added.installID == "123456")
        precondition(headerID(firstBytes) == added.installID)
        precondition(firstBytes == original)
        precondition(added.byteCount == original.count)
        precondition(added.sha256 == WatchFaceLibraryStore.sha256(firstBytes))
        precondition(added.modelProfile == "xiaomi-smart-band-8")

        // Re-importing identical face content does not create another library item.
        let duplicate = try store.importFace(
            originalID: "123456", name: "Example copy", data: original, faceCount: 2,
            sourceFilename: "example-copy.bin", previewOffset: nil, previewWidth: nil, previewHeight: nil
        )
        guard case .duplicate(let duplicateEntry) = duplicate else { fatalError("Expected exact duplicate") }
        precondition(duplicateEntry.recordID == added.recordID)
        precondition(store.entries.count == 1)

        // Different content with the same source ID receives a unique ID at import time.
        // The file on disk already contains that ID; installData is byte-identical.
        let changed = makeBIN(id: "123456", marker: 0x31)
        precondition(store.hasIDCollision(originalID: "123456", data: changed))
        let collision = try store.importFace(
            originalID: "123456", name: "Different face", data: changed, faceCount: 2,
            sourceFilename: "different.bin", previewOffset: nil, previewWidth: nil, previewHeight: nil
        )
        guard case .added(let collisionEntry) = collision else { fatalError("ID collision should be added with a new ID") }
        precondition(collisionEntry.originalID == "123456")
        precondition(collisionEntry.installID != "123456")
        precondition(collisionEntry.installID.allSatisfy(\.isNumber))
        precondition(collisionEntry.installID != added.installID)

        let storedCollision = try store.data(for: collisionEntry)
        precondition(headerID(storedCollision) == collisionEntry.installID)
        precondition(storedCollision[0xA7] == changed[0xA7])
        let installCopy = try store.installData(for: collisionEntry)
        precondition(installCopy == storedCollision)

        // Same content under its assigned ID resolves to the existing library file.
        let sameFaceWithAssignedID = makeBIN(id: collisionEntry.installID, marker: 0x31)
        precondition(!store.hasIDCollision(
            originalID: collisionEntry.installID,
            data: sameFaceWithAssignedID,
            occupiedIDs: [collisionEntry.installID]
        ))
        let knownContent = try store.importFace(
            originalID: collisionEntry.installID, name: "Same face with new filename",
            data: sameFaceWithAssignedID, faceCount: 2,
            sourceFilename: "same-content-new-id.bin", previewOffset: nil, previewWidth: nil,
            previewHeight: nil, occupiedIDs: [collisionEntry.installID]
        )
        guard case .duplicate(let knownEntry) = knownContent else {
            fatalError("Same face content with a different ID should reuse the library record")
        }
        precondition(knownEntry.recordID == collisionEntry.recordID)

        // A collision with a face already on the band is also rewritten before it is saved.
        let third = makeBIN(id: "777", marker: 0x32)
        precondition(store.hasIDCollision(originalID: "777", data: third, occupiedIDs: ["777"]))
        let withInstalledCollision = try store.importFace(
            originalID: "777", name: "Installed ID collision", data: third, faceCount: 2,
            sourceFilename: "installed-collision.bin", previewOffset: nil, previewWidth: nil,
            previewHeight: nil, occupiedIDs: ["777"]
        )
        guard case .added(let thirdEntry) = withInstalledCollision else {
            fatalError("Installed ID collision should be added")
        }
        let storedThird = try store.data(for: thirdEntry)
        precondition(thirdEntry.installID != "777")
        precondition(headerID(storedThird) == thirdEntry.installID)
        precondition(thirdEntry.installID != collisionEntry.installID)

        // Reassigning an older library item also rewrites its persistent BIN before upload.
        let reassigned = try store.assignUniqueInstallID(
            for: added,
            excluding: [collisionEntry.installID, thirdEntry.installID]
        )
        let reassignedData = try store.data(for: reassigned)
        precondition(headerID(reassignedData) == reassigned.installID)
        precondition(reassigned.installID != "123456")

        let reloaded = WatchFaceLibraryStore(directoryURL: root)
        precondition(reloaded.entries.count == 3, "The JSON index did not persist all entries")
        let reloadAssigned = try reloaded.data(for: reassigned)
        let reloadCollision = try reloaded.data(for: collisionEntry)
        let reloadThird = try reloaded.data(for: thirdEntry)
        precondition(headerID(reloadAssigned) == reassigned.installID)
        precondition(headerID(reloadCollision) == collisionEntry.installID)
        precondition(headerID(reloadThird) == thirdEntry.installID)

        let storedURL = root.appendingPathComponent(reassigned.storedFilename)
        try Data([0xFF]).write(to: storedURL, options: .atomic)
        do {
            _ = try reloaded.data(for: reassigned)
            fatalError("Expected checksum verification to reject modified bytes")
        } catch WatchFaceLibraryStore.Failure.checksumMismatch {
            // Expected: a modified local file must never be installed.
        }

        try reloaded.delete(reassigned)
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
                originalID: "999", name: "Must not overwrite index", data: makeBIN(id: "999", marker: 0x33),
                faceCount: 2, sourceFilename: "do-not-import.bin", previewOffset: nil,
                previewWidth: nil, previewHeight: nil
            )
            fatalError("A corrupt index must block imports")
        } catch WatchFaceLibraryStore.Failure.indexUnavailable {
            // Expected: do not overwrite a damaged metadata index.
        }
        let preservedIndex = try Data(contentsOf: corruptIndex)
        precondition(preservedIndex == corruptBytes)
        // A successful install association survives a new store instance (app relaunch).
        let associationRoot = root.appendingPathComponent("associations", isDirectory: true)
        let firstBandID = UUID()
        let mergedBandID = UUID()
        let associationStore = WatchFaceAssociationStore(directoryURL: associationRoot)
        try associationStore.associate(bandID: firstBandID, faceID: "123456", recordID: added.recordID)

        let relaunchedAssociationStore = WatchFaceAssociationStore(directoryURL: associationRoot)
        precondition(
            relaunchedAssociationStore.records(for: firstBandID)["123456"] == added.recordID,
            "A saved watch-face association was lost when the store was recreated"
        )

        // Only a successful inventory reconciliation prunes a face that is no longer on the band.
        try relaunchedAssociationStore.reconcile(bandID: firstBandID, installedFaceIDs: ["123456"])
        precondition(relaunchedAssociationStore.records(for: firstBandID)["123456"] == added.recordID)
        try relaunchedAssociationStore.reconcile(bandID: firstBandID, installedFaceIDs: [])
        precondition(relaunchedAssociationStore.records(for: firstBandID).isEmpty)

        // Associations from a duplicate saved-band record move to the surviving band UUID.
        try relaunchedAssociationStore.associate(
            bandID: firstBandID, faceID: "123456", recordID: added.recordID
        )
        try relaunchedAssociationStore.associate(
            bandID: mergedBandID, faceID: collisionEntry.installID, recordID: collisionEntry.recordID
        )
        try relaunchedAssociationStore.moveAssociations(from: mergedBandID, to: firstBandID)
        let mergedRecords = relaunchedAssociationStore.records(for: firstBandID)
        precondition(mergedRecords["123456"] == added.recordID)
        precondition(mergedRecords[collisionEntry.installID] == collisionEntry.recordID)
        precondition(relaunchedAssociationStore.records(for: mergedBandID).isEmpty)

        // Removing a library file removes its links from every saved band.
        try relaunchedAssociationStore.removeLibraryRecord(recordID: collisionEntry.recordID)
        precondition(relaunchedAssociationStore.records(for: firstBandID)[collisionEntry.installID] == nil)

        // Explicitly removing a watch from Freeband clears the remaining saved associations.
        try relaunchedAssociationStore.removeBand(bandID: firstBandID)
        precondition(relaunchedAssociationStore.records(for: firstBandID).isEmpty)

        let corruptAssociationRoot = root.appendingPathComponent("corrupt-associations", isDirectory: true)
        try FileManager.default.createDirectory(at: corruptAssociationRoot, withIntermediateDirectories: true)
        let corruptAssociationBytes = Data("{not-json".utf8)
        try corruptAssociationBytes.write(
            to: corruptAssociationRoot.appendingPathComponent("associations.json"),
            options: .atomic
        )
        let corruptAssociationStore = WatchFaceAssociationStore(directoryURL: corruptAssociationRoot)
        precondition(corruptAssociationStore.loadError != nil)
        do {
            try corruptAssociationStore.associate(
                bandID: firstBandID, faceID: "123456", recordID: added.recordID
            )
            fatalError("A corrupt association index must not be overwritten")
        } catch WatchFaceAssociationStore.Failure.indexUnavailable {
            // Expected: preserve the existing on-disk data.
        }
        let preservedAssociations = try Data(
            contentsOf: corruptAssociationRoot.appendingPathComponent("associations.json")
        )
        precondition(preservedAssociations == corruptAssociationBytes)

        print("PASS watch-face library: BIN ID integrity, de-duplication, collision/reassignment, checksum and index safety; association persistence, inventory pruning, library/band deletion and duplicate-band migration")
    }
}
