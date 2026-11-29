import SwiftUI
import UniformTypeIdentifiers
import CoreFoundation
import CoreGraphics
import UIKit

struct WatchFaceManagementView: View {
    let band: Band

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var link: BandLink
    @StateObject private var libraryStore = WatchFaceLibraryStore()
    @State private var selectedLibraryRecordID: UUID?
    @State private var libraryDeleteCandidate: WatchFaceLibraryEntry?
    @State private var showingLibraryDeleteConfirmation = false
    @State private var libraryThumbnails: [UUID: UIImage] = [:]
    @State private var importNotice: String?
    @State private var deleteCandidate: WatchFace?
    @State private var showingDeleteConfirmation = false
    @State private var didAutoLoad = false
    @State private var showingImporter = false
    @State private var importedFace: ImportedWatchFace?
    @State private var compatibilityReport: WatchFaceCompatibilityReport?
    @State private var showingInspector = false
    @State private var showingInstallConfirmation = false
    @State private var activeAlert: WatchFaceAlert?
    @State private var importError: String?

    private struct WatchFaceAlert {
        let title: String
        let message: String
    }

    private var isBusy: Bool { link.phase.isBusy }
    private var watchFaceProfile: WatchFaceProfile? {
        WatchFaceProfile.resolve(
            isBand8: Band.family(name: band.name, model: band.model) == .band8
        )
    }


    var body: some View {
        List {
            if watchFaceProfile == nil {
                Section {
                    Label(String(localized: "Watch-face management is not yet supported for this device."), systemImage: "hourglass")
                        .foregroundStyle(.secondary)
                    Text(String(localized: "A tested watch-face profile is not available for this band yet."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(String(localized: "Work in progress"))
                }
            } else {
            Section {
                if link.watchFaces.isEmpty {
                    if !isBusy {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(String(localized: "No watch faces installed"))
                            .font(.headline)
                        Text(String(localized: "Tap refresh to read the watch faces installed on your band."))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                    }
                } else {
                    ForEach(link.watchFaces) { face in
                        faceRow(face)
                    }
                }
            } header: {
                Text(String(localized: "Installed on the band"))
            } footer: {
                Text(String(localized: "Close Mi Fitness before managing watch faces. Only faces the band marks as deletable can be deleted, and active faces cannot be deleted."))
            }

            Section {
                if libraryStore.entries.isEmpty {
                    Text(String(localized: "No saved watch faces yet."))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(libraryStore.entries) { entry in
                        HStack(alignment: .top, spacing: 12) {
                            if let thumbnail = libraryThumbnails[entry.recordID] {
                                Image(uiImage: thumbnail)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 54, height: 112)
                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                            } else {
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(Color.secondary.opacity(0.10))
                                    .frame(width: 54, height: 112)
                                    .overlay {
                                        Image(systemName: "watchface.applewatch.case")
                                            .foregroundStyle(.secondary)
                                    }
                            }
                            VStack(alignment: .leading, spacing: 5) {
                                Text(entry.originalName)
                                    .font(.body.weight(.medium))
                                Text(entry.sourceFilename)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text("Band ID: \(entry.installID)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                if entry.installID != entry.originalID {
                                    Text("Source ID: \(entry.originalID) · unique ID assigned")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Text(String.localizedStringWithFormat(
                                    String(localized: "%lld bytes · %lld styles"),
                                    Int64(entry.byteCount), Int64(entry.faceCount)
                                ))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("SHA-256: \(entry.sha256.prefix(12))…")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.tertiary)
                                if let width = entry.previewWidth, let height = entry.previewHeight {
                                    Text("Preview: \(width) × \(height)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text(String(localized: "Preview unavailable"))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Text(entry.importedAt, style: .date)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                libraryInstallStatus(for: entry)
                                HStack {
                                    Spacer()
                                    Button {
                                        openLibraryEntry(entry)
                                    } label: {
                                        Image(systemName: "eye")
                                    }
                                    .buttonStyle(.bordered)
                                    .accessibilityLabel(Text(String(localized: "Preview watch face")))
                                    Button(role: .destructive) {
                                        libraryDeleteCandidate = entry
                                        showingLibraryDeleteConfirmation = true
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.bordered)
                                    .accessibilityLabel(Text(String(localized: "Delete saved file")))
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                if let importedFace {
                    Divider()
                    VStack(alignment: .leading, spacing: 10) {
                        Text(String(localized: "Selected watch-face preview"))
                            .font(.headline)
                        WatchFacePreviewPairView(
                            normalPreview: compatibilityReport?.preview,
                            aodPreview: compatibilityReport?.aodPreview,
                            aodNote: compatibilityReport?.aodPreviewNote
                        )
                        Text(importedFace.name).font(.subheadline.weight(.medium))
                        Text("Source ID: \(importedFace.id)").font(.caption.monospaced()).foregroundStyle(.secondary)
                        if let selectedEntry = libraryStore.entries.first(where: { $0.recordID == selectedLibraryRecordID }),
                           selectedEntry.installID != selectedEntry.originalID {
                            Text("Band ID: \(selectedEntry.installID)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        if let previewSummary = compatibilityReport?.previewSummary {
                            Text(previewSummary).font(.caption).foregroundStyle(.secondary)
                        }
                        if let report = compatibilityReport, report.hasWarnings {
                            ForEach(report.warnings) { warning in
                                Label(warning.message, systemImage: "exclamationmark.triangle")
                                    .font(.footnote).foregroundStyle(.orange)
                            }
                        }
                        if compatibilityReport?.inspection != nil {
                            Button {
                                showingInspector = true
                            } label: {
                                Label(String(localized: "Inspect BIN structure"), systemImage: "doc.text.magnifyingglass")
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(.vertical, 8)
                }
                if let loadError = libraryStore.loadError {
                    Text(loadError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                if let importNotice {
                    Text(importNotice)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                HStack {
                    Text(String(localized: "Watch-face library"))
                    Spacer()
                    Button {
                        showingImporter = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                    .disabled(isBusy)
                    .accessibilityLabel(Text(String(localized: "Add BIN to watch-face library")))
                }
            } footer: {
                Text(String(localized: "BIN files are stored on this iPhone. Original files are preserved; ID collisions are assigned a unique ID for installation."))
            }

            if case .failed = link.phase, link.purpose.isWatchFaceOperation {
                Section {
                    Text(link.phase.label)
                        .font(.footnote)
                        .foregroundStyle(.red)
                } header: {
                    Text(String(localized: "Watch-face operation failed"))
                }
            }

            if let importError {
                Section {
                    Text(importError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                } header: {
                    Text(String(localized: "Couldn't open watch-face file"))
                }
            }


            }
            }
        }
        .listStyle(.insetGrouped)
        .sheet(isPresented: $showingInspector) {
            if let inspection = compatibilityReport?.inspection, let importedFace {
                NavigationStack {
                    WatchFaceBINInspectorView(data: importedFace.data, inspection: inspection)
                }
            }
        }
        .navigationTitle(String(localized: "Watch faces"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if watchFaceProfile != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: refresh) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel(Text(String(localized: "Refresh watch faces")))
                    .disabled(isBusy)
                }
            }
        }
        .task {
            loadLibraryThumbnails()
        }
        .task {
            guard watchFaceProfile != nil, !didAutoLoad else { return }
            guard link.watchFaces.isEmpty else {
                didAutoLoad = true
                return
            }
            // Do not consume the one automatic load attempt while another BLE session owns the link.
            guard !isBusy else { return }
            didAutoLoad = true
            refresh()
        }
        .onChange(of: link.phase) { _, phase in
            if case .done = phase,
               case .watchFaceInstall(let installedID, _, _) = link.purpose,
               link.watchFaces.contains(where: { $0.id == installedID && $0.isActive }),
               let installedEntry = libraryStore.entries.first(where: { $0.installID == installedID }) {
                do {
                    try libraryStore.markInstalled(installedEntry, installedID: installedID)
                } catch {
                    importError = error.localizedDescription
                }
            }
            if case .failed(let message) = phase {
                // Only failed mutations that can change the installed inventory need a blocking
                // acknowledgement followed by one read-only refresh. Inventory-read failures and
                // all other errors remain inline and never trigger another operation.
                switch link.purpose {
                case .watchFaceSet, .watchFaceDelete, .watchFaceInstall:
                    activeAlert = WatchFaceAlert(
                        title: String(localized: "Watch-face operation failed"),
                        message: "\(message)\n\n\(String(localized: "The failed operation will not be repeated. After you acknowledge this message, Freeband will read the installed watch-face list again."))"
                    )
                default:
                    break
                }
            }
            guard watchFaceProfile != nil, !didAutoLoad, link.watchFaces.isEmpty else { return }
            // If this screen was opened during sync, run its requested initial read only after a
            // normal/partial session end. A failed session is never followed by an automatic retry.
            switch phase {
            case .done, .partial(_):
                didAutoLoad = true
                refresh()
            default:
                break
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [UTType(filenameExtension: "bin") ?? .data],
            allowsMultipleSelection: false
        ) { result in
            do {
                importError = nil
                importNotice = nil
                let urls = try result.get()
                guard let url = urls.first else { return }
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                guard let profile = watchFaceProfile else {
                    throw WatchFaceLibraryStore.Failure.metadataMismatch
                }
                let face = try profile.parseFile(data)
                let report = profile.analyze(face)
                let preview = MiWatchFacePreview.inspect(data)
                let previewOffset = readPreviewOffset(data)
                let filename = url.lastPathComponent
                let saved = try libraryStore.importFace(
                    originalID: face.id,
                    name: face.name,
                    data: data,
                    faceCount: face.faceCount,
                    sourceFilename: filename,
                    previewOffset: previewOffset,
                    previewWidth: preview?.width,
                    previewHeight: preview?.height,
                    occupiedIDs: Set(link.watchFaces.map(\.id))
                )
                switch saved {
                case .added(let entry):
                    importedFace = face
                    compatibilityReport = report
                    selectedLibraryRecordID = entry.recordID
                    if let preview = report.preview {
                        libraryThumbnails[entry.recordID] = makePreviewImage(preview)
                    }
                    importNotice = entry.installID == entry.originalID
                        ? String(localized: "Added to the watch-face library.")
                        : String(localized: "ID collision detected. A unique installation ID was assigned; the original BIN remains unchanged.")
                case .duplicate(let entry):
                    importedFace = face
                    compatibilityReport = report
                    selectedLibraryRecordID = entry.recordID
                    if let preview = report.preview {
                        libraryThumbnails[entry.recordID] = makePreviewImage(preview)
                    }
                    importNotice = String(localized: "This exact BIN is already in the library; its saved entry is selected.")
                case .idConflict:
                    throw WatchFaceLibraryStore.Failure.invalidAssignedID
                }
            } catch {
                importedFace = nil
                compatibilityReport = nil
                selectedLibraryRecordID = nil
                importNotice = nil
                importError = error.localizedDescription
            }
        }
        .confirmationDialog(
            String(localized: "Install this watch face?"),
            isPresented: $showingInstallConfirmation,
            titleVisibility: .visible
        ) {
            Button(String(localized: "Install"), role: .destructive) {
                guard let recordID = selectedLibraryRecordID,
                      let entry = libraryStore.entries.first(where: { $0.recordID == recordID }),
                      let profile = watchFaceProfile else { return }
                do {
                    let installData = try libraryStore.installData(for: entry)
                    let face = try profile.parseFile(installData)
                    guard face.id == entry.installID else {
                        throw WatchFaceLibraryStore.Failure.metadataMismatch
                    }
                    model.start(band, .watchFaceInstall(id: face.id, name: face.name, data: installData))
                } catch {
                    importError = error.localizedDescription
                }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "The library keeps the original BIN unchanged. If its ID collided, Freeband installs a temporary copy with the unique ID shown in the library. The watch is checked again before installation."))
        }
        .alert(activeAlert?.title ?? "", isPresented: Binding(
            get: { activeAlert != nil },
            set: { if !$0 { activeAlert = nil } }
        )) {
            Button(String(localized: "OK"), role: .cancel) {
                activeAlert = nil
                refresh()
            }
        } message: {
            Text(activeAlert?.message ?? "")
        }
        .confirmationDialog(
            String(localized: "Delete this saved watch-face file?"),
            isPresented: $showingLibraryDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(String(localized: "Delete saved file"), role: .destructive) {
                guard let entry = libraryDeleteCandidate else { return }
                do {
                    try libraryStore.delete(entry)
                    libraryThumbnails.removeValue(forKey: entry.recordID)
                    if selectedLibraryRecordID == entry.recordID {
                        selectedLibraryRecordID = nil
                        importedFace = nil
                        compatibilityReport = nil
                    }
                } catch {
                    importError = error.localizedDescription
                }
                libraryDeleteCandidate = nil
            }
            Button(String(localized: "Cancel"), role: .cancel) {
                libraryDeleteCandidate = nil
            }
        } message: {
            Text(String(localized: "This removes the saved BIN from this iPhone only. It does not delete a face from the band."))
        }
        .confirmationDialog(
            String(localized: "Delete this watch face?"),
            isPresented: $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(String(localized: "Delete"), role: .destructive) {
                guard let face = deleteCandidate else { return }
                model.start(band, .watchFaceDelete(face.id))
                deleteCandidate = nil
            }
            Button(String(localized: "Cancel"), role: .cancel) {
                deleteCandidate = nil
            }
        } message: {
            Text(deleteCandidate?.name ?? "")
        }
    }

    @ViewBuilder
    private func faceRow(_ face: WatchFace) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(face.name)
                        .font(.body.weight(.medium))
                    Text("ID: \(face.id)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if face.isActive {
                    Label(String(localized: "Active"), systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.green)
                }
            }

            if !face.isActive || face.canDelete {
                HStack {
                    if !face.isActive {
                        Button(String(localized: "Set as active")) {
                            model.start(band, .watchFaceSet(face.id))
                        }
                        .buttonStyle(.bordered)
                        .disabled(isBusy)
                    }
                    if face.canDelete && !face.isActive {
                        Spacer()
                        Button(role: .destructive) {
                            deleteCandidate = face
                            showingDeleteConfirmation = true
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(Text(String(localized: "Delete watch face")))
                        .disabled(isBusy)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func libraryInstallStatus(for entry: WatchFaceLibraryEntry) -> some View {
        if let progress = link.watchFaceUploadProgress,
           progress.id == entry.installID,
           progress.stage == .failed {
            VStack(alignment: .leading, spacing: 6) {
                Label(progress.label, systemImage: "xmark.octagon.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.red)
                Button {
                    selectedLibraryRecordID = entry.recordID
                    showingInstallConfirmation = true
                } label: {
                    Label(String(localized: "Try again"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(isBusy)
            }
        } else if let progress = link.watchFaceUploadProgress,
                  progress.id == entry.installID,
                  link.phase.isBusy {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    if progress.stage == .uploading, let fraction = progress.fraction {
                        Text(progress.label)
                            .font(.caption.weight(.medium))
                        Spacer()
                        Text("\(Int(fraction * 100))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else {
                        ProgressView()
                            .controlSize(.small)
                        Text(progress.label)
                            .font(.caption.weight(.medium))
                    }
                }
                if progress.stage == .uploading, let fraction = progress.fraction {
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                    Text(String.localizedStringWithFormat(
                        String(localized: "%lld of %lld upload parts acknowledged"),
                        Int64(progress.completedParts), Int64(progress.totalParts)
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        } else if link.watchFaces.contains(where: { $0.id == entry.installID }) {
            if libraryStore.isConfirmedInstalled(entry, installedID: entry.installID) {
                Label(String(localized: "Installed"), systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Label(String(localized: "ID collision · face not verified"), systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.orange)
                    Text(String(localized: "The band returns the ID and name, not the BIN content. Freeband cannot confirm this is the same face."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button {
                        assignNewIDAndPrepareInstall(entry)
                    } label: {
                        Label(String(localized: "Install with a new ID"), systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isBusy)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if entry.installID != entry.originalID,
                   link.watchFaces.contains(where: { $0.id == entry.originalID }) {
                    Text(String(localized: "Another face uses the source ID. This BIN has a separate installation ID."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button {
                    selectedLibraryRecordID = entry.recordID
                    showingInstallConfirmation = true
                } label: {
                    Label(String(localized: "Install on band"), systemImage: "arrow.down.to.line")
                }
                .buttonStyle(.borderedProminent)
                .disabled(isBusy)
            }
        }
    }

    private func assignNewIDAndPrepareInstall(_ entry: WatchFaceLibraryEntry) {
        do {
            let updated = try libraryStore.assignUniqueInstallID(
                for: entry,
                excluding: Set(link.watchFaces.map(\.id))
            )
            selectedLibraryRecordID = updated.recordID
            showingInstallConfirmation = true
            importError = nil
        } catch {
            importError = error.localizedDescription
        }
    }

    private func openLibraryEntry(_ entry: WatchFaceLibraryEntry) {
        do {
            guard let profile = watchFaceProfile else {
                throw WatchFaceLibraryStore.Failure.metadataMismatch
            }
            let data = try libraryStore.data(for: entry)
            let face = try profile.parseFile(data)
            guard face.id == entry.originalID else {
                throw WatchFaceLibraryStore.Failure.metadataMismatch
            }
            importedFace = face
            compatibilityReport = profile.analyze(face)
            selectedLibraryRecordID = entry.recordID
            importError = nil
            importNotice = nil
        } catch {
            importError = error.localizedDescription
            importedFace = nil
            compatibilityReport = nil
            selectedLibraryRecordID = nil
        }
    }

    private func loadLibraryThumbnails() {
        for entry in libraryStore.entries where libraryThumbnails[entry.recordID] == nil {
            guard let data = try? libraryStore.data(for: entry),
                  let preview = MiWatchFacePreview.decode(data),
                  let image = makePreviewImage(preview) else { continue }
            libraryThumbnails[entry.recordID] = image
        }
    }

    private func readPreviewOffset(_ data: Data) -> Int? {
        guard data.count >= 0x24 else { return nil }
        let bytes = [UInt8](data)
        let value = UInt64(bytes[0x20]) | (UInt64(bytes[0x21]) << 8) |
            (UInt64(bytes[0x22]) << 16) | (UInt64(bytes[0x23]) << 24)
        return value <= UInt64(Int.max) ? Int(value) : nil
    }

    private func makePreviewImage(_ preview: MiWatchFacePreview) -> UIImage? {
        let bytes = [UInt8](preview.rgba)
        guard bytes.count == preview.width * preview.height * 4,
              let providerData = bytes.withUnsafeBufferPointer({
                  CFDataCreate(kCFAllocatorDefault, $0.baseAddress, $0.count)
              }),
              let provider = CGDataProvider(data: providerData),
              let image = CGImage(width: preview.width, height: preview.height,
                                  bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: preview.width * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil,
                                  shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: image)
    }

    private func refresh() {
        model.start(band, .watchFaces)
    }
}
