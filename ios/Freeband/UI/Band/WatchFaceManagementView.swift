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
    private var isInstalling: Bool {
        if case .watchFaceInstall = link.purpose { return isBusy }
        return false
    }
    private var isLoading: Bool { isBusy && (link.purpose == .watchFaces || isInstalling) }
    private var watchFaceProfile: WatchFaceProfile? {
        WatchFaceProfile.resolve(
            isBand8: Band.family(name: band.name, model: band.model) == .band8
        )
    }

    private var matchingInstalledFace: WatchFace? {
        guard let importedFace else { return nil }
        return link.watchFaces.first(where: { $0.id == importedFace.id })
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
                if isLoading {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text(isInstalling
                             ? String(localized: "Installing watch face…")
                             : String(localized: "Loading watch faces…"))
                    }
                }

                if link.watchFaces.isEmpty && !isLoading {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(String(localized: "No watch faces installed"))
                            .font(.headline)
                        Text(String(localized: "Tap refresh to read the watch faces installed on your band."))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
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
                                Text("ID: \(entry.originalID)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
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
                                HStack {
                                    Button(String(localized: "Use this face")) {
                                        openLibraryEntry(entry)
                                    }
                                    .buttonStyle(.bordered)
                                    if selectedLibraryRecordID == entry.recordID {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(.green)
                                    }
                                    Spacer()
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
                if let loadError = libraryStore.loadError {
                    Text(loadError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            } header: {
                Text(String(localized: "Watch-face library"))
            } footer: {
                Text(String(localized: "BIN files are stored on this iPhone. Original file bytes are preserved; the library does not read face images back from the band."))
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

            Section {
                Button {
                    showingImporter = true
                } label: {
                    Label(String(localized: "Choose .bin watch-face file"), systemImage: "square.and.arrow.down")
                }
                .disabled(isBusy)

                if let importNotice {
                    Text(importNotice)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if let importedFace {
                    VStack(alignment: .leading, spacing: 10) {
                        WatchFacePreviewPairView(
                            normalPreview: compatibilityReport?.preview,
                            aodPreview: compatibilityReport?.aodPreview,
                            aodNote: compatibilityReport?.aodPreviewNote
                        )
                        Text(importedFace.name)
                            .font(.headline)
                        Text("ID: \(importedFace.id)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                        Text("\(String(localized: "Xiaomi watch-face file")) · \(importedFace.data.count) \(String(localized: "bytes"))")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if let previewSummary = compatibilityReport?.previewSummary {
                            Text(previewSummary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if compatibilityReport != nil {
                            Text(String(localized: "The inspector reads face tables, element coordinates, widget references and image-resource metadata. It cannot guarantee how the band firmware will render every element or data source."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if compatibilityReport?.inspection != nil {
                                Button {
                                    showingInspector = true
                                } label: {
                                    Label(String(localized: "Inspect BIN structure"), systemImage: "doc.text.magnifyingglass")
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        if let report = compatibilityReport, report.hasWarnings {
                            VStack(alignment: .leading, spacing: 6) {
                                Label(String(localized: "Potential compatibility issue"),
                                      systemImage: "exclamationmark.triangle.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.orange)
                                ForEach(report.warnings) { warning in
                                    Text(warning.message)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                Text(String(localized: "This check is advisory only. You can still continue with installation."))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        }
                        if matchingInstalledFace != nil {
                            Label(String(localized: "A watch face with this ID is already installed"), systemImage: "exclamationmark.triangle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.orange)
                            Text(String(localized: "Delete the matching watch face from the band before installing this file. If it is active, activate another face first. Freeband will not delete it automatically."))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Button(matchingInstalledFace == nil
                               ? String(localized: "Install and activate")
                               : String(localized: "Delete matching face to continue")) {
                            showingInstallConfirmation = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(red: 0.08, green: 0.29, blue: 0.58))
                        .foregroundStyle(.white)
                        .disabled(isBusy || matchingInstalledFace != nil || selectedLibraryRecordID == nil)
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text(String(localized: "Import a watch face"))
            } footer: {
                Text(String(localized: "Files with a recognized Xiaomi watch-face signature and ID can be imported. Compatibility warnings are advisory and do not block installation. Keep the band charged and close Mi Fitness during installation."))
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
                    previewHeight: preview?.height
                )
                switch saved {
                case .added(let entry):
                    importedFace = face
                    compatibilityReport = report
                    selectedLibraryRecordID = entry.recordID
                    if let preview = report.preview {
                        libraryThumbnails[entry.recordID] = makePreviewImage(preview)
                    }
                    importNotice = String(localized: "Saved to the watch-face library. The original BIN is unchanged.")
                case .duplicate(let entry):
                    importedFace = face
                    compatibilityReport = report
                    selectedLibraryRecordID = entry.recordID
                    if let preview = report.preview {
                        libraryThumbnails[entry.recordID] = makePreviewImage(preview)
                    }
                    importNotice = String(localized: "This exact BIN is already in the library; its saved copy is selected.")
                case .idConflict(let existing):
                    importedFace = nil
                    compatibilityReport = nil
                    selectedLibraryRecordID = nil
                    importNotice = nil
                    importError = String.localizedStringWithFormat(
                        String(localized: "A different BIN with ID %@ is already saved. The existing library file was kept and this file was not imported. Assigning a new ID is disabled until a safe BIN rewrite is verified."),
                        existing.originalID
                    )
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
                    let originalData = try libraryStore.data(for: entry)
                    let face = try profile.parseFile(originalData)
                    guard face.id == entry.originalID else {
                        throw WatchFaceLibraryStore.Failure.metadataMismatch
                    }
                    model.start(band, .watchFaceInstall(id: face.id, name: face.name, data: originalData))
                } catch {
                    importError = error.localizedDescription
                }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "The saved original BIN will be installed unchanged. The watch will be checked again before installation; any matching face must be deleted manually first."))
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
