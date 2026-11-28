import Foundation

@main
@MainActor
struct WatchFaceLibraryTests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("WatchFaceLibraryTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let original = Data([0x5A, 0xA5, 0x34, 0x12, 0x10, 0x20, 0x30])
        let store = WatchFaceLibraryStore(directoryURL: root)
        let result = try store.importFace(
            originalID: "123456",
            name: "Example",
            data: original,
            faceCount: 2,
            sourceFilename: "example.bin",
            previewOffset: 168,
            previewWidth: 122,
            previewHeight: 310
        )

        guard case .added(let added) = result else {
            fatalError("Expected the first BIN to be added")
        }
        let firstRead = try store.data(for: added)
        precondition(firstRead == original, "Original bytes changed after saving")
        precondition(added.byteCount == original.count)
        precondition(added.sha256 == WatchFaceLibraryStore.sha256(original))
        precondition(added.modelProfile == "xiaomi-smart-band-8")

        let duplicate = try store.importFace(
            originalID: "123456",
            name: "Example",
            data: original,
            faceCount: 2,
            sourceFilename: "example-copy.bin",
            previewOffset: 168,
            previewWidth: 122,
            previewHeight: 310
        )
        guard case .duplicate(let duplicateEntry) = duplicate else {
            fatalError("Expected an exact SHA-256 duplicate")
        }
        precondition(duplicateEntry.recordID == added.recordID)
        precondition(store.entries.count == 1, "A duplicate created a second entry")

        let changed = Data([0x5A, 0xA5, 0x34, 0x12, 0x10, 0x20, 0x31])
        let conflict = try store.importFace(
            originalID: "123456",
            name: "Different face",
            data: changed,
            faceCount: 2,
            sourceFilename: "different.bin",
            previewOffset: 168,
            previewWidth: 122,
            previewHeight: 310
        )
        guard case .idConflict(let keptEntry) = conflict else {
            fatalError("Expected an ID collision")
        }
        precondition(keptEntry.recordID == added.recordID)
        precondition(store.entries.count == 1, "An ID collision replaced or duplicated the original entry")

        let reloaded = WatchFaceLibraryStore(directoryURL: root)
        precondition(reloaded.entries.count == 1, "The JSON index did not persist")
        let reloadedBytes = try reloaded.data(for: added)
        precondition(reloadedBytes == original, "Reload did not preserve the original BIN")

        let storedURL = root.appendingPathComponent(added.storedFilename)
        try Data([0xFF]).write(to: storedURL, options: .atomic)
        do {
            _ = try reloaded.data(for: added)
            fatalError("Expected checksum verification to reject modified bytes")
        } catch WatchFaceLibraryStore.Failure.checksumMismatch {
            // Expected: a modified local file must never be installed.
        }

        try reloaded.delete(added)
        precondition(reloaded.entries.isEmpty, "Explicit library deletion did not remove the entry")

        let corruptRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("WatchFaceLibraryCorrupt-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: corruptRoot) }
        try FileManager.default.createDirectory(at: corruptRoot, withIntermediateDirectories: true)
        let corruptIndex = corruptRoot.appendingPathComponent("library.json")
        let corruptBytes = Data("{not-json".utf8)
        try corruptBytes.write(to: corruptIndex, options: .atomic)
        let corruptStore = WatchFaceLibraryStore(directoryURL: corruptRoot)
        precondition(corruptStore.loadError != nil, "A corrupt index should be reported")
        do {
            _ = try corruptStore.importFace(
                originalID: "999",
                name: "Must not overwrite index",
                data: original,
                faceCount: 2,
                sourceFilename: "do-not-import.bin",
                previewOffset: nil,
                previewWidth: nil,
                previewHeight: nil
            )
            fatalError("A corrupt index must block imports")
        } catch WatchFaceLibraryStore.Failure.indexUnavailable {
            // Expected: do not overwrite a damaged metadata index.
        }
        let preservedIndex = try Data(contentsOf: corruptIndex)
        precondition(preservedIndex == corruptBytes, "A corrupt index was overwritten")

        print("PASS watch-face library: persistence, immutable bytes, SHA-256 duplicate, ID collision, checksum protection, corrupt-index protection, explicit deletion")
    }
}
