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
    /// Why getting or removing a file failed.
    @State private var actionError: String?
    /// The files on disk, looked at when the record changes.
    @State private var checks: ResearchFileChecks?
    /// Bumped to look again: files may change while Verbinal is behind.
    @State private var looked = 0
    /// What each FITS file here holds, from its headers, by name: names the
    /// viewer Open and Open In use (plans 56, 57).
    @State private var contents: [String: FITSContent] = [:]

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

                // Actions: they wrap rather than cut a word off, as Search's
                // do. In one line at 720 points all nine were cut to their
                // icons, and the row reached past the window.
                FlowLayout(spacing: 8) {
                    #if os(macOS)
                    if let primary = observation.openableFiles.first {
                        // Open acts on the main file, CADC's pick; Open In on
                        // every file here — the `_x1d` beside an `_flt` (plan 57).
                        let isFITS = FileHelper.isFITS(name: primary.name)
                        Button {
                            model.open(primary, of: observation)
                        } label: {
                            if isFITS {
                                Label(Self.openTitle(contents[primary.name]), systemImage: Self.openIcon(contents[primary.name]))
                            } else {
                                Label("Open File", systemImage: "doc")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(checks?.missing.contains(primary.name) == true)
                        .keyboardShortcut("o")
                        .help(Text("Opens \(primary.name)"))
                        if observation.openableFiles.contains(where: { FileHelper.isFITS(name: $0.name) }) {
                            openInMenu
                        }

                        Button {
                            model.revealInFinder(observation)
                        } label: {
                            Label("Reveal in Finder", systemImage: "folder")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut("r", modifiers: [.command, .shift])

                        if checks?.problem != nil, observation.hasMainFile {
                            Button {
                                actionError = nil
                                Task { await model.download(observation) }
                            } label: {
                                Label("Download Again", systemImage: "arrow.down.circle")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("The kept file is missing, cannot be opened, or holds nothing — fetch it again into this record")
                        }
                    } else if let file = observation.allFiles.first(where: { $0.places.inStorage }) {
                        Button {
                            actionError = nil
                            Task {
                                do {
                                    _ = try await model.transfer.fetch(file.name, of: observation.id)
                                } catch {
                                    actionError = String(localized: "Could not get the file: \(error.localizedDescription)")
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
                            actionError = nil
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

                    #if os(macOS)
                    if !observation.allFiles.isEmpty {
                        moveToButton
                    }
                    #endif

                    // Every file of this record on this Mac: the Files rows no
                    // longer have their own Remove (plan 46).
                    #if os(macOS)
                    if observation.openableFiles.count > 1 {
                        Button {
                            removingFiles = true
                        } label: {
                            Label("Remove Files…", systemImage: "minus.circle")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Choose which of this record's files to delete from this computer; the observation and its notes stay")
                        .pointable("research.removeFiles", opens: "Remove Files")
                    }
                    #endif
                    if let only = observation.openableFiles.first, !severalOnMac {
                        Button {
                            showRemoveFileConfirm = true
                        } label: {
                            Label("Remove File…", systemImage: "minus.circle")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Delete the file from this computer and keep the observation and its notes")
                        .uiPresented("Remove the File?", .confirmation, isPresented: $showRemoveFileConfirm)
                        .confirmationDialog("Remove the file of \"\(title)\"?", isPresented: $showRemoveFileConfirm) {
                            Button("Remove File", role: .destructive) {
                                actionError = nil
                                Task {
                                    do { try await model.removeFile(named: only.name, of: observation) } catch {
                                        actionError = String(localized: "Could not remove the file: \(error.localizedDescription)")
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
                        if observation.places.onMac {
                            Text("This will remove its files from disk. This cannot be undone.")
                        } else {
                            Text("This removes the observation and its place in Research. Its notes are kept.")
                        }
                    }
                }

                if let actionError {
                    Text(actionError).font(.caption).foregroundStyle(.red)
                }

                if !observation.allFiles.isEmpty {
                    ResearchFilesSection(observation: observation, checks: checks)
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

                    if observation.hasFiles {
                        // All its files (plan 57); each one's path is in Files above.
                        let here = observation.openableFiles
                        if here.count == 1, let only = here.first {
                            metadataRow("Path", only.isMain ? (observation.localURL?.path ?? only.localPath) : only.localPath)
                        } else {
                            metadataRow("Files", "\(observation.allFiles.count)")
                        }
                        if let size = observation.filesSize {
                            metadataRow("Size", SharedFormatters.bytes(size))
                        }
                        metadataRow("Downloaded", formatDate(observation.downloadedAt))
                        if let checks {
                            let missing = here.map(\.name).filter(checks.missing.contains)
                            metadataRow("Exists", missing.isEmpty ? String(localized: "Yes")
                                        : String(localized: "Missing: \(missing.joined(separator: ", "))"))
                        }
                        if let problem = checks?.problem {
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
        // The files looked at once per record and its files, not on every redraw.
        .task(id: filesKey) {
            let record = observation
            let found = await Task.detached { ResearchFileChecks.of(record) }.value
            guard !Task.isCancelled else { return }
            checks = found
            #if os(macOS)
            // Name the viewer the router will pick for each file (the same header sniff).
            let read = await Self.contents(of: record.openableFiles)
            if !Task.isCancelled { contents = read }
            #endif
        }
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            looked += 1
        }
        #endif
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
            // A run that outlives its sheet closes that sheet, not the next one.
            MoveToSheet(model: sheet) { if model.moveTo?.id == sheet.id { model.moveTo = nil } }
        }
        #endif
    }

    /// Changes when the record's files do, or are to be looked at again.
    private var filesKey: String {
        let files = observation.allFiles.map { "\($0.localPath)|\($0.size ?? -1)|\($0.downloadedAt.timeIntervalSince1970)" }
        return (["\(observation.id)", "\(observation.downloadedAt.timeIntervalSince1970)", "\(looked)"] + files)
            .joined(separator: "\n")
    }

    /// Several of them: Remove Files… asks which (macOS; one at a time elsewhere).
    private var severalOnMac: Bool {
        #if os(macOS)
        observation.openableFiles.count > 1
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
                set: {
                    // Closing this record's sheet never closes another's.
                    if $0 == nil, model.moveTo?.recordID != observation.id { return }
                    model.moveTo = $0
                })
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

    /// What each FITS file holds, read from its headers alone.
    nonisolated static func contents(of files: [KeptFile]) async -> [String: FITSContent] {
        var found: [String: FITSContent] = [:]
        for file in files where file.local.exists && FileHelper.isFITS(name: file.name) {
            guard !Task.isCancelled, let url = file.local.grantedURL else { continue }
            found[file.name] = await AppState.fitsContent(url)
        }
        return found
    }

    static func openIcon(_ content: FITSContent?) -> String {
        switch content {
        case .cube?: "cube"
        case .spectrum?: "chart.xyaxis.line"
        default: "star.circle"
        }
    }

    /// Every FITS file here, each with the viewers it can be read in: any
    /// in the FITS Viewer, as images or a table; a cube in Cube Viewer; a
    /// spectrum in Spec Viewer (plans 56, 57).
    var openInMenu: some View {
        Menu {
            ForEach(observation.openableFiles.filter { FileHelper.isFITS(name: $0.name) }) { file in
                Section(file.name) {
                    Button("FITS Viewer") { model.open(file, of: observation, in: .astronomy(.fits)) }
                    if contents[file.name] == .cube {
                        Button("Cube Viewer") { model.open(file, of: observation, in: .astronomy(.cube)) }
                    }
                    if contents[file.name] == .spectrum {
                        Button("Spec Viewer") { model.open(file, of: observation, in: .spec) }
                    }
                }
            }
        } label: {
            Text("Open In")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .controlSize(.small)
        .help(Text("Open one of its files in a viewer"))
        .pointable("research.openIn")
    }
}
#endif
