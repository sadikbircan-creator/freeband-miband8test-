import SwiftUI
import UniformTypeIdentifiers
import CoreFoundation
import CoreGraphics
import UIKit

private struct WatchFaceListItem: Identifiable {
    let id: String
    let libraryEntry: WatchFaceLibraryEntry?
    let installedFace: WatchFace?
}

struct WatchFaceManagementView: View {
    let band: Band

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var link: BandLink
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var libraryStore = WatchFaceLibraryStore()
    @StateObject private var associationStore = WatchFaceAssociationStore.shared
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
    /// The persisted links for this saved Band record.
    private var linkedLibraryRecords: [String: UUID] {
        associationStore.records(for: band.id)
    }

    private struct WatchFaceAlert {
        let title: String
        let message: String
        var confirmTitle: String? = nil
        var onConfirm: (() -> Void)? = nil
        var dismissTitle: String? = nil
        var onDismiss: (() -> Void)? = nil
        var refreshAfterDismiss = true
    }

    private var isBusy: Bool { link.phase.isBusy }
    /// Do not reuse a cached inventory from a different selected band.
    private var currentBandFaces: [WatchFace] {
        link.bandID == band.id ? link.watchFaces : []
    }

    private var watchFaceProfile: WatchFaceProfile? {
        WatchFaceProfile.resolve(
            isBand8: Band.family(name: band.name, model: band.model) == .band8
        )
    }

    /// One combined list: linked library rows first, then every band-only/unknown face.
    /// Matching requires a persisted association created after a successful Freeband install;
    /// equal IDs alone never create a relationship.
    private var combinedFaceRows: [WatchFaceListItem] {
        let facesByID = Dictionary(
            currentBandFaces.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var rows: [WatchFaceListItem] = []
        var linkedIDs = Set<String>()

        for entry in libraryStore.entries {
            let face = facesByID[entry.installID].flatMap { installed in
                linkedLibraryRecords[installed.id] == entry.recordID ? installed : nil
            }
            if let face { linkedIDs.insert(face.id) }
            rows.append(WatchFaceListItem(
                id: "library-\(entry.recordID.uuidString)",
                libraryEntry: entry,
                installedFace: face
            ))
        }

        for face in currentBandFaces where !linkedIDs.contains(face.id) {
            rows.append(WatchFaceListItem(
                id: "band-\(face.id)",
                libraryEntry: nil,
                installedFace: face
            ))
        }
        return rows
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
                if link.purpose == .watchFaces && isBusy {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(String(localized: "Reading watch-face list…"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                if combinedFaceRows.isEmpty && !isBusy {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(String(localized: "No watch faces found"))
                            .font(.headline)
                        Text(String(localized: "Refresh the list or add a BIN file to the library."))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                } else {
                    ForEach(combinedFaceRows) { item in
                        combinedFaceRow(item)
                    }
                }

                if let loadError = libraryStore.loadError {
                    Text(loadError).font(.footnote).foregroundStyle(.red)
                }
                if let associationError = associationStore.loadError {
                    Text(associationError).font(.footnote).foregroundStyle(.red)
                }
                if let importNotice {
                    Text(importNotice).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                HStack {
                    Text(String(localized: "Watch faces"))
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
                Text(String(localized: "Library faces show a preview. A face remains linked to the watch after Freeband installs that exact library item, even after the app closes. The link is removed only when the face is deleted from the watch, its library file is removed, or the watch is removed from Freeband. Equal IDs alone do not count."))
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
                    .disabled(isBusy || !link.canRefreshWatchFaceList)
                }
            }
        }
        .task {
            loadLibraryThumbnails()
        }
        .task {
            guard watchFaceProfile != nil, !didAutoLoad else { return }
            // Read a fresh inventory whenever this screen instance starts. Its session-only
            // library links are intentionally empty, even when a previous screen left cached IDs.
            // Do not start while another BLE session owns the link.
            guard !isBusy else { return }
            didAutoLoad = true
            refresh()
        }
        .onChange(of: link.phase) { _, phase in
            if case .done = phase {
                switch link.purpose {
                case .watchFaceInstall(let installedID, _, _):
                    if link.bandID == band.id,
                       link.watchFaces.contains(where: { $0.id == installedID }),
                       let entry = libraryStore.entries.first(where: { $0.installID == installedID }) {
                        do {
                            try associationStore.associate(
                                bandID: band.id,
                                faceID: installedID,
                                recordID: entry.recordID
                            )
                        } catch {
                            importError = error.localizedDescription
                        }
                    }
                case .watchFaceDelete(let deletedID):
                    if link.bandID == band.id {
                        do {
                            try associationStore.removeAssociation(bandID: band.id, faceID: deletedID)
                        } catch {
                            importError = error.localizedDescription
                        }
                    }
                case .watchFaces:
                    if link.bandID == band.id {
                        let currentIDs = Set(currentBandFaces.map(\.id))
                        do {
                            try associationStore.reconcile(bandID: band.id, installedFaceIDs: currentIDs)
                        } catch {
                            importError = error.localizedDescription
                        }
                    }
                default:
                    break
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
                let preview = MiWatchFacePreview.inspect(data)
                let previewOffset = readPreviewOffset(data)
                let filename = url.lastPathComponent
                let occupiedIDs = Set(currentBandFaces.map(\.id))
                let report = profile.analyze(face)
                let hasIDCollision = libraryStore.hasIDCollision(originalID: face.id, data: face.data, occupiedIDs: occupiedIDs)

                if report.hasWarnings || hasIDCollision {
                    let message = watchFaceImportReviewMessage(
                        report: report,
                        hasIDCollision: hasIDCollision
                    )
                    activeAlert = WatchFaceAlert(
                        title: String(localized: "Review watch-face file"),
                        message: message,
                        confirmTitle: String(localized: "Continue import"),
                        onConfirm: {
                            saveImportedFace(
                                face,
                                sourceFilename: filename,
                                previewOffset: previewOffset,
                                previewWidth: preview?.width,
                                previewHeight: preview?.height
                            )
                        },
                        dismissTitle: String(localized: "Cancel"),
                        refreshAfterDismiss: false
                    )
                } else {
                    saveImportedFace(
                        face,
                        sourceFilename: filename,
                        previewOffset: previewOffset,
                        previewWidth: preview?.width,
                        previewHeight: preview?.height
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
            Text(String(localized: "The BIN in the library already contains the ID shown in the list. Freeband sends this exact stored file to the band; the watch inventory is checked before upload."))
        }
        .alert(activeAlert?.title ?? "", isPresented: Binding(
            get: { activeAlert != nil },
            set: { if !$0 { activeAlert = nil } }
        )) {
            if let alert = activeAlert,
               let confirmTitle = alert.confirmTitle,
               let onConfirm = alert.onConfirm {
                Button(confirmTitle) {
                    activeAlert = nil
                    onConfirm()
                }
            }
            Button(activeAlert?.dismissTitle ?? String(localized: "OK"), role: .cancel) {
                let alert = activeAlert
                activeAlert = nil
                alert?.onDismiss?()
                if alert?.refreshAfterDismiss ?? true {
                    refresh()
                }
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
                guard !isLibraryEntryLockedDuringUpload(entry) else {
                    importError = String(localized: "Cannot remove a BIN while it is being uploaded.")
                    libraryDeleteCandidate = nil
                    return
                }
                do {
                    try libraryStore.delete(entry)
                    try associationStore.removeLibraryRecord(recordID: entry.recordID)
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
    private func combinedFaceRow(_ item: WatchFaceListItem) -> some View {
        if let entry = item.libraryEntry {
            libraryFaceRow(entry, installedFace: item.installedFace)
        } else if let face = item.installedFace {
            bandOnlyFaceRow(face)
        }
    }

    private func libraryFaceRow(_ entry: WatchFaceLibraryEntry, installedFace: WatchFace?) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 12) {
                if let thumbnail = libraryThumbnails[entry.recordID] {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 58, height: 120)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.secondary.opacity(0.10))
                        .frame(width: 58, height: 120)
                        .overlay {
                            VStack(spacing: 5) {
                                Image(systemName: "watchface.applewatch.case")
                                Text(String(localized: "Preview unavailable"))
                                    .font(.system(size: 8))
                                    .multilineTextAlignment(.center)
                            }
                            .foregroundStyle(.secondary)
                            .padding(3)
                        }
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.originalName)
                        .font(.body.weight(.medium))
                    Label(String(localized: "In library"), systemImage: "books.vertical.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(String.localizedStringWithFormat(String(localized: "ID: %@"), entry.installID))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    if entry.assignedID != nil {
                        Text(String.localizedStringWithFormat(
                            String(localized: "Source ID: %@"),
                            entry.originalID
                        ))
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                    }
                    if let installedFace {
                        Label(String(localized: "Installed on band"), systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        if installedFace.isActive {
                            Label(String(localized: "Active"), systemImage: "checkmark.circle.fill")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.green)
                        }
                    } else {
                        Label(String(localized: "Not linked to band"), systemImage: "minus.circle")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Text(String.localizedStringWithFormat(
                        String(localized: "%lld bytes · %lld styles"),
                        Int64(entry.byteCount), Int64(entry.faceCount)
                    ))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    libraryInstallControls(for: entry, installedFace: installedFace)
                }
            }

            HStack {
                Spacer()
                Button {
                    openLibraryEntry(entry)
                    showingInspector = true
                } label: {
                    Label(String(localized: "Inspect BIN"), systemImage: "doc.text.magnifyingglass")
                }
                .buttonStyle(.bordered)
                Button(role: .destructive) {
                    libraryDeleteCandidate = entry
                    showingLibraryDeleteConfirmation = true
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.bordered)
                .disabled(isLibraryEntryLockedDuringUpload(entry))
                .accessibilityLabel(Text(String(localized: "Remove from library")))
                .accessibilityHint(Text(isLibraryEntryLockedDuringUpload(entry)
                    ? String(localized: "Cannot remove a BIN while it is being uploaded.")
                    : ""))
            }
        }
        .padding(.vertical, 5)
    }

    @ViewBuilder
    private func libraryInstallControls(
        for entry: WatchFaceLibraryEntry,
        installedFace: WatchFace?
    ) -> some View {
        if let progress = link.watchFaceUploadProgress,
           progress.id == entry.installID,
           progress.stage == .cancelled {
            VStack(alignment: .leading, spacing: 6) {
                Label(progress.label, systemImage: "xmark.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                if link.watchFaceUploadRecoveryPending {
                    Label(String(localized: "Waiting for the band to release Bluetooth…"), systemImage: "hourglass")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(link.canRefreshWatchFaceList
                        ? String(localized: "Refresh the watch-face list to retry sooner, or wait a few seconds.")
                        : String(localized: "Wait a few seconds for the Bluetooth connection to close."))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Button {
                    selectedLibraryRecordID = entry.recordID
                    showingInstallConfirmation = true
                } label: {
                    Label(String(localized: "Try again"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(isBusy || link.watchFaceUploadRecoveryPending)
            }
        } else if let progress = link.watchFaceUploadProgress,
           progress.id == entry.installID,
           progress.stage == .failed {
            VStack(alignment: .leading, spacing: 6) {
                Label(progress.label, systemImage: "xmark.octagon.fill")
                    .font(.caption.weight(.medium))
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
                        Text(progress.label).font(.caption.weight(.medium))
                        Spacer()
                        Text("\(Int(fraction * 100))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Button(role: .destructive) {
                            link.cancelWatchFaceUpload()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(String(localized: "Cancel upload")))
                    } else {
                        ProgressView().controlSize(.small)
                        Text(progress.label).font(.caption.weight(.medium))
                    }
                }
                if progress.stage == .uploading, let fraction = progress.fraction {
                    ProgressView(value: fraction).progressViewStyle(.linear)
                    Text(String.localizedStringWithFormat(
                        String(localized: "%lld of %lld upload parts acknowledged"),
                        Int64(progress.completedParts), Int64(progress.totalParts)
                    ))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 3)
        } else if let installedFace {
            HStack(spacing: 8) {
                if !installedFace.isActive {
                    Button(String(localized: "Set active")) {
                        model.start(band, .watchFaceSet(installedFace.id))
                    }
                    .buttonStyle(.bordered)
                    .disabled(isBusy)
                }
                if installedFace.canDelete && !installedFace.isActive {
                    Button(role: .destructive) {
                        deleteCandidate = installedFace
                        showingDeleteConfirmation = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(Text(String(localized: "Delete from band")))
                    .disabled(isBusy)
                }
            }
        } else if currentBandFaces.contains(where: { $0.id == entry.installID }) {
            VStack(alignment: .leading, spacing: 5) {
                Label(String(localized: "Same ID, different or unknown face"), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
                Text(String(localized: "This band item is not linked to this library file. Freeband will not treat matching IDs as proof."))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Button {
                    assignNewIDAndPrepareInstall(entry)
                } label: {
                    Label(String(localized: "Assign a new ID and install"), systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.borderedProminent)
                .disabled(isBusy)
            }
        } else {
            Button {
                selectedLibraryRecordID = entry.recordID
                showingInstallConfirmation = true
            } label: {
                Label(String(localized: "Install on band"), systemImage: "arrow.down.to.line")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0.00, green: 0.35, blue: 0.61))
            .controlSize(.large)
            .disabled(isBusy)
        }
    }

    private func bandOnlyFaceRow(_ face: WatchFace) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 12) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.10))
                    .frame(width: 58, height: 120)
                    .overlay {
                        VStack(spacing: 5) {
                            Image(systemName: "watchface.applewatch.case")
                            Text(String(localized: "Preview unavailable"))
                                .font(.system(size: 8))
                                .multilineTextAlignment(.center)
                        }
                        .foregroundStyle(.secondary)
                        .padding(3)
                    }
                VStack(alignment: .leading, spacing: 5) {
                    Text(face.name).font(.body.weight(.medium))
                    Label(String(localized: "On band only · unknown"), systemImage: "watchface.applewatch.case")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(String.localizedStringWithFormat(String(localized: "ID: %@"), face.id))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Text(String(localized: "This face is not linked to a BIN in the library. Its contents cannot be read back from the band."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if face.isActive {
                        Label(String(localized: "Active"), systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.green)
                    }
                }
            }
            HStack {
                if !face.isActive {
                    Button(String(localized: "Set active")) {
                        model.start(band, .watchFaceSet(face.id))
                    }
                    .buttonStyle(.bordered)
                    .disabled(isBusy)
                }
                Spacer()
                if face.canDelete && !face.isActive {
                    Button(role: .destructive) {
                        deleteCandidate = face
                        showingDeleteConfirmation = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(Text(String(localized: "Delete from band")))
                    .disabled(isBusy)
                }
            }
        }
        .padding(.vertical, 5)
    }

    private func watchFaceImportReviewMessage(
        report: WatchFaceCompatibilityReport,
        hasIDCollision: Bool
    ) -> String {
        var sections: [String] = []
        if report.hasWarnings {
            sections.append(String(localized: "Compatibility warnings were found:"))
            sections.append(report.warnings.map(\.message).joined(separator: "\n\n"))
            sections.append(String(localized: "These warnings do not prevent import, but some elements may look different or may not display correctly on the band."))
        }
        if hasIDCollision {
            sections.append(String(localized: "ID collision detected"))
            sections.append(String(localized: "A face with this ID already exists on the band or in the library. Freeband will generate a random unique ID and write it into the BIN before saving."))
        }
        return sections.joined(separator: "\n\n")
    }

    private func saveImportedFace(
        _ face: ImportedWatchFace,
        sourceFilename: String,
        previewOffset: Int?,
        previewWidth: Int?,
        previewHeight: Int?
    ) {
        do {
            let occupiedIDs = Set(currentBandFaces.map(\.id))
            let saved = try libraryStore.importFace(
                originalID: face.id,
                name: face.name,
                data: face.data,
                faceCount: face.faceCount,
                sourceFilename: sourceFilename,
                previewOffset: previewOffset,
                previewWidth: previewWidth,
                previewHeight: previewHeight,
                occupiedIDs: occupiedIDs
            )
            switch saved {
            case .added(let entry):
                selectedLibraryRecordID = entry.recordID
                openLibraryEntry(entry)
                loadLibraryThumbnails()
                if let assignedID = entry.assignedID {
                    importNotice = String.localizedStringWithFormat(
                        String(localized: "ID collision detected. A new unique ID (%@) was assigned to this BIN."),
                        assignedID
                    )
                } else {
                    importNotice = String(localized: "Added to the library.")
                }
            case .duplicate(let entry):
                selectedLibraryRecordID = entry.recordID
                openLibraryEntry(entry)
                loadLibraryThumbnails()
                importNotice = String(localized: "This BIN content is already in the library; the existing item was selected.")
            case .idConflict:
                throw WatchFaceLibraryStore.Failure.invalidAssignedID
            }
            importError = nil
        } catch {
            importedFace = nil
            compatibilityReport = nil
            selectedLibraryRecordID = nil
            importNotice = nil
            importError = error.localizedDescription
        }
    }

    private func assignNewIDAndPrepareInstall(_ entry: WatchFaceLibraryEntry) {
        activeAlert = WatchFaceAlert(
            title: String(localized: "ID collision detected"),
            message: String(localized: "A watch face with this ID is already present on the band. Freeband will assign a random unique ID and write it into the library BIN before installation."),
            confirmTitle: String(localized: "Assign new ID"),
            onConfirm: {
                performAssignNewIDAndPrepareInstall(entry)
            },
            dismissTitle: String(localized: "Cancel"),
            refreshAfterDismiss: false
        )
    }

    private func performAssignNewIDAndPrepareInstall(_ entry: WatchFaceLibraryEntry) {
        do {
            let updated = try libraryStore.assignUniqueInstallID(
                for: entry,
                excluding: Set(currentBandFaces.map(\.id))
            )
            selectedLibraryRecordID = updated.recordID
            openLibraryEntry(updated)
            importNotice = String.localizedStringWithFormat(
                String(localized: "ID collision detected. A new unique ID (%@) was assigned to this BIN."),
                updated.installID
            )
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
            guard face.id == entry.installID else {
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

    private func isLibraryEntryLockedDuringUpload(_ entry: WatchFaceLibraryEntry) -> Bool {
        guard link.phase.isBusy,
              case .watchFaceInstall(let uploadingID, _, _) = link.purpose else { return false }
        return uploadingID == entry.installID
    }

    private func refresh() {
        model.start(band, .watchFaces)
    }
}
