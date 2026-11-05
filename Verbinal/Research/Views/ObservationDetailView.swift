// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

struct ObservationDetailView: View {
    let observation: DownloadedObservation
    var model: ResearchModel
    @Environment(\.openURL) private var openURL
    @State private var showDeleteConfirm = false
    @State private var showRemoveFileConfirm = false
    /// Remove Files… for a record with several files on this Mac (plan 46).
    @State private var removingFiles = false
    /// The cutout editor, open on this observation.
    @State private var cutoutEditor: CutoutEditorModel?
    /// Why removing the file failed.
    @State private var removeFileError: String?
    /// What is wrong with the kept file, checked when the record changes.
    @State private var keptFileProblem: DownloadedFileCheck.Problem?
    /// True when the downloaded FITS file is a spectral cube, so the Open
    /// button can name the Cube Viewer the router will actually pick.
    /// What the file holds, from its headers: names the viewer Open uses (plan 56).
    @State private var content: FITSContent?

    private var title: String {
        observation.targetName.isEmpty ? observation.observationID : observation.targetName
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Preview image
                if let previewStr = observation.previewURL ?? observation.thumbnailURL,
                   let previewURL = URL(string: previewStr) {
                    AsyncImage(url: previewURL) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFit()
                                .frame(minHeight: 120, maxHeight: 280)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        case .failure:
                            imagePlaceholder
                        case .empty:
                            ProgressView()
                                .frame(height: 200)
                        @unknown default:
                            EmptyView()
                        }
                    }
                    .frame(maxWidth: .infinity)
                }

                // Title
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.title2.bold())
                    if let original = model.observationStore.original(of: observation) {
                        Label(String(localized: "A duplicate of \(original.observationID.isEmpty ? original.publisherID : original.observationID), kept under a malformed ID — Research keeps the observation under the corrected one, so this record can be deleted."),
                              systemImage: "doc.on.doc")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("\(observation.collection) \u{2014} \(observation.observationID)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if let cutout = observation.cutout {
                    cutoutBanner(cutout)
                }

                // Actions
                HStack(spacing: 12) {
                    #if os(macOS)
                    if let fileURL = observation.localURL {
                        let isFITS = FileHelper.isFITS(fileURL.pathExtension.lowercased())
                        Button {
                            model.openFile(observation)
                        } label: {
                            if isFITS {
                                Label(Self.openTitle(content), systemImage: Self.openIcon(content))
                            } else {
                                Label("Open File", systemImage: "doc")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(!observation.fileExists)
                        .keyboardShortcut("o")
                        .task(id: fileURL) {
                            // Name the viewer the router will pick (the same header sniff).
                            guard observation.fileExists, isFITS else { content = nil; return }
                            content = await AppState.fitsContent(fileURL)
                        }
                        if isFITS {
                            openInMenu
                                .disabled(!observation.fileExists)
                        }

                        Button {
                            model.revealInFinder(observation)
                        } label: {
                            Label("Reveal in Finder", systemImage: "folder")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut("r", modifiers: [.command, .shift])

                        if keptFileProblem != nil {
                            Button {
                                Task { await model.download(observation) }
                            } label: {
                                Label("Download Again", systemImage: "arrow.down.circle")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("The kept file is missing, cannot be opened, or holds nothing — fetch it again into this record")
                        }
                    } else if let file = observation.mainKeptFile, file.places.inStorage {
                        Button {
                            Task {
                                do {
                                    let fetched = try await model.transfer.fetch(file.name, of: observation.id)
                                    if model.selectedObservation?.id == fetched.id { model.selectedObservation = fetched }
                                } catch {
                                    removeFileError = String(localized: "Could not get the file: \(error.localizedDescription)")
                                }
                            }
                        } label: {
                            Label("Get from Storage", systemImage: "icloud.and.arrow.down")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(model.transfer.storage == nil || model.transfer.isBusy(file.name, of: observation.id))
                        .help(model.transfer.storage == nil
                              ? Text("Sign in to CANFAR to get the file from your storage")
                              : Text("Copy the file from your storage to this Mac; it stays in your storage"))
                    } else {
                        Button {
                            Task { await model.download(observation) }
                        } label: {
                            Label("Download", systemImage: "arrow.down.circle")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .help("Fetch this observation's file from CADC")
                    }
                    #endif

                    if let url = TAPClient.detailURL(publisherID: observation.publisherID) {
                        Button {
                            openURL(url)
                        } label: {
                            Label("View on CADC", systemImage: "safari")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    if !observation.isCutout {
                        Button {
                            cutoutEditor = CutoutEditorModel(publisherID: observation.publisherID, details: observation,
                                                             sources: { [model, pid = observation.publisherID] in
                                                                 await model.cutoutSources(publisherID: pid)
                                                             })
                        } label: {
                            Label("Cut Out…", systemImage: "scissors")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Download only part of a file, cut on CADC's side")
                        .opens("Cut Out")
                    }

                    Button {
                        PlatformClipboard.copy(observation.facts.detailsText)
                    } label: {
                        Label("Copy Details", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Copy this observation's details — ID, position, instrument, date — as text")

                    Spacer()

                    #if os(macOS)
                    if !observation.allFiles.isEmpty {
                        moveToButton
                    }
                    #endif

                    // Every file of this record on this Mac: the Files rows no
                    // longer have their own Remove (plan 46).
                    #if os(macOS)
                    if localFiles.count > 1 {
                        Button {
                            removingFiles = true
                        } label: {
                            Label("Remove Files…", systemImage: "doc.badge.minus")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Choose which of this record's files to delete from this computer; the observation and its notes stay")
                        .pointable("research.removeFiles", opens: "Remove Files")
                    }
                    #endif
                    if let only = localFiles.first, !severalOnMac {
                        Button {
                            showRemoveFileConfirm = true
                        } label: {
                            Label("Remove File…", systemImage: "doc.badge.minus")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Delete the file from this computer and keep the observation and its notes")
                        .uiPresented("Remove the File?", .confirmation, isPresented: $showRemoveFileConfirm)
                        .confirmationDialog("Remove the file of \"\(title)\"?", isPresented: $showRemoveFileConfirm) {
                            Button("Remove File", role: .destructive) {
                                Task {
                                    do { try await model.removeFile(named: only.name, of: observation) } catch {
                                        removeFileError = String(localized: "Could not remove the file: \(error.localizedDescription)")
                                    }
                                }
                            }
                        } message: {
                            if only.places.inStorage {
                                Text("The copy on this Mac is deleted. The one in your storage stays, and you can get it back.")
                            } else {
                                Text("The file is deleted from this computer. The observation, its details and notes stay in Research, and Download fetches the file again.")
                            }
                        }
                    }

                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.delete)
                    .uiPresented("Delete the Observation?", .confirmation, isPresented: $showDeleteConfirm)
                    .confirmationDialog(
                        "Delete \"\(title)\"?",
                        isPresented: $showDeleteConfirm
                    ) {
                        Button("Delete", role: .destructive) {
                            model.deleteObservation(observation)
                        }
                    } message: {
                        if observation.isDownloaded {
                            Text("This will remove the file from disk. This cannot be undone.")
                        } else {
                            Text("This removes the observation and its place in Research. Its notes are kept.")
                        }
                    }
                }

                if let removeFileError {
                    Text(removeFileError).font(.caption).foregroundStyle(.red)
                }

                if !observation.allFiles.isEmpty {
                    ResearchFilesSection(observation: observation, model: model)
                }

                Divider()

                // Metadata
                VStack(alignment: .leading, spacing: 6) {
                    Text("Metadata")
                        .font(.subheadline.bold())

                    metadataRow("Collection", observation.collection)
                    metadataRow("Observation ID", observation.observationID)
                    metadataRow("Target", observation.targetName)
                    metadataRow("Instrument", observation.instrument)
                    metadataRow("Filter", observation.filter)
                    metadataRow("RA", observation.ra)
                    metadataRow("Dec", observation.dec)
                    metadataRow("Start Date", CellFormatters.formatMJDDate(observation.startDate))
                    metadataRow("Cal. Level", CellFormatters.formatCalibrationLevel(observation.calLevel))

                    Divider()

                    Text("File Info")
                        .font(.subheadline.bold())

                    if let fileURL = observation.localURL {
                        metadataRow("Path", fileURL.path)
                        if let size = observation.fileSize {
                            metadataRow("Size", SharedFormatters.bytes(size))
                        }
                        metadataRow("Downloaded", formatDate(observation.downloadedAt))
                        metadataRow("Exists", observation.fileExists ? String(localized: "Yes") : String(localized: "Missing"))
                        if let problem = keptFileProblem {
                            Label(problem.message, systemImage: "exclamationmark.triangle")
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        metadataRow("File", String(localized: "Not downloaded"))
                        metadataRow("Saved", formatDate(observation.downloadedAt))
                    }
                }

                Divider()

                ObservationNotesView(
                    publisherID: observation.publisherID,
                    store: model.noteStore
                )
            }
            .padding()
        }
        // The kept file looked at once per record and file, not on every redraw.
        .task(id: "\(observation.id)|\(observation.localPath)|\(observation.downloadedAt.timeIntervalSince1970)") {
            keptFileProblem = observation.fileProblem
        }
        .uiPresented("Cut Out", .sheet, item: $cutoutEditor)
        .sheet(item: $cutoutEditor) { editor in
            CutoutEditorView(model: editor) { spec in
                Task { await model.downloadCutout(of: editor.details, spec) }
            }
        }
        #if os(macOS)
        .uiPresented("Remove Files", .sheet, isPresented: $removingFiles)
        .sheet(isPresented: $removingFiles) {
            RemoveFilesSheet(observation: observation, model: model) { removingFiles = false }
        }
        .uiPresented("Move To", .sheet, item: moveToBinding)
        .sheet(item: moveToBinding) { sheet in
            MoveToSheet(model: sheet) { model.moveTo = nil }
        }
        #endif
    }

    /// This record's files on this Mac.
    private var localFiles: [KeptFile] { observation.allFiles.filter { $0.places.onMac } }

    /// Several of them: Remove Files… asks which (macOS; one at a time elsewhere).
    private var severalOnMac: Bool {
        #if os(macOS)
        localFiles.count > 1
        #else
        false
        #endif
    }

    #if os(macOS)
    /// Move To… (plan 46): this record's files to the person's storage, or
    /// back to this Mac — this record only: a cutout is not its original.
    private var moveToButton: some View {
        let signedIn = model.transfer.storage != nil
        let busy = observation.allFiles.contains { model.transfer.isBusy($0.name, of: observation.id) }
        return Button {
            model.openMoveTo(observation)
        } label: {
            Label("Move To…", systemImage: "arrow.left.arrow.right")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(!signedIn || busy)
        .help(!signedIn ? Text("Sign in to CANFAR to move files to and from your storage")
              : busy ? Text("Moving — see the activity bar")
              : Text("Copy or move this record's files between this Mac and your storage"))
        .pointable("research.moveTo", opens: "Move To")
    }

    private var moveToBinding: Binding<MoveToModel?> {
        Binding(get: { model.moveTo.flatMap { $0.recordID == observation.id ? $0 : nil } },
                set: { model.moveTo = $0 })
    }
    #endif

    private var imagePlaceholder: some View {
        VStack {
            Image(systemName: "photo")
                .font(.title)
                .foregroundStyle(.secondary)
            Text("No preview available")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(height: 200)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 8).fill(.quaternary))
    }

    /// A cutout says what it is part of, and leads back to the whole.
    private func cutoutBanner(_ cutout: CutoutSpec) -> some View {
        let original = model.observationStore.whole(publisherID: observation.publisherID)
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: "scissors").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Cutout of \(CutoutSpec.artifactFileName(cutout.artifactID))").font(.callout.bold())
                Text(cutout.summary).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Spacer()
            Button("Original Observation") {
                model.selectedObservation = original
            }
            .controlSize(.small)
            .disabled(original == nil)
            .help(original == nil ? "The complete observation is not in Research" : "Show the complete observation this was cut from")
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
    }

    private func metadataRow(_ label: LocalizedStringKey, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.caption.bold())
                .frame(width: 110, alignment: .trailing)
                .foregroundStyle(.secondary)
            Text(value.isEmpty ? String(localized: "-") : value)
                .font(.caption)
                .textSelection(.enabled)
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }

    private func formatDate(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }
}

#if os(macOS)
extension ObservationDetailView {
    /// The viewer Open uses, as the router decides it (plan 56).
    static func openTitle(_ content: FITSContent?) -> LocalizedStringKey {
        switch content {
        case .cube?: "Open in Cube Viewer"
        case .spectrum?: "Open in Spec Viewer"
        default: "Open in FITS Viewer"
        }
    }

    static func openIcon(_ content: FITSContent?) -> String {
        switch content {
        case .cube?: "cube"
        case .spectrum?: "chart.xyaxis.line"
        default: "star.circle"
        }
    }

    /// The other viewers the file can be read in: any FITS file as images
    /// or a table in the FITS Viewer; a cube in Cube Viewer; a spectrum in
    /// Spec Viewer.
    var openInMenu: some View {
        Menu {
            Button("FITS Viewer") { model.openFile(observation, in: .astronomy(.fits)) }
            if content == .cube {
                Button("Cube Viewer") { model.openFile(observation, in: .astronomy(.cube)) }
            }
            if content == .spectrum {
                Button("Spec Viewer") { model.openFile(observation, in: .spec) }
            }
        } label: {
            Text("Open In")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .controlSize(.small)
        .help(Text("Open the file in another viewer"))
        .pointable("research.openIn")
    }
}
#endif
