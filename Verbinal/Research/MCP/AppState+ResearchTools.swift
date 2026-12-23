// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import Foundation
import VerbinalKit

/// Research: downloaded observations, their notes, and the bundle export.
extension AppState {
    func makeListDownloadedObservationsTool(store: ObservationStore, notes: ObservationNoteStore) -> ListDownloadedObservationsTool {
        ListDownloadedObservationsTool(snapshot: {
            let records = await MainActor.run {
                store.observations.map { ($0, store.original(of: $0)?.id.uuidString, notes.note(for: $0.publisherID)) }
            }
            // Each file is looked for on disk: off the main thread.
            return records.map { Self.flatten($0.0, duplicateOf: $0.1, note: $0.2) }
        }, noteMatches: { @MainActor text in ResearchFilter(text, notes: notes).noteMatches })
    }

    func makeGetDownloadedObservationTool(store: ObservationStore, notes: ObservationNoteStore) -> GetDownloadedObservationTool {
        GetDownloadedObservationTool(lookup: { @MainActor raw in
            let record = try store.recordForTool(raw)
            return Self.flatten(record, duplicateOf: store.original(of: record)?.id.uuidString, note: notes.note(for: record.publisherID))
        })
    }

    func makeGetObservationNotesTool(store: ObservationNoteStore) -> GetObservationNotesTool {
        GetObservationNotesTool(lookup: { @MainActor pid in
            guard let note = store.note(for: pid) else { return nil }
            return ObservationNoteOut(
                publisherID: note.publisherID,
                text: note.text,
                rating: note.rating,
                tags: note.tags,
                createdAt: note.createdAt,
                modifiedAt: note.modifiedAt,
                isEmpty: note.isEmpty
            )
        })
    }

    // MARK: - Records without their file

    func makeShowResearchObservationTool() -> LiveActionTool<ResearchActions.ShowArgs> {
        ResearchActions.show { [weak self] args in
            guard let self else { return "App state unavailable" }
            return await MainActor.run {
                let store = self.researchModel.observationStore
                guard let record = store.record(identifiedBy: args.id) else { return store.missingRecordWords(args.id) }
                self.researchModel.selectedObservation = record
                self.navigateTo(.research)
                self.agentsService.activityStore.append(.live(
                    kind: "show_research_observation",
                    summary: "Showed \(record.targetName.isEmpty ? record.observationID : record.targetName) in Research",
                    origin: .external(clientID: "show_research_observation")))
                return nil
            }
        }
    }

    /// Keeping an observation without its file, and removing a file while
    /// keeping the observation.
    func makeResearchRecordAppliers(describe: @escaping ResearchRecordDescriber,
                                    activity: AgentActivityStore) -> [any ProposalApplier] {
        [
            SaveObservationToResearchApplier(save: { [weak self] payload, attribution in
                guard let self else { throw ProposalApplyError.backendError("app state gone") }
                var record = await describe(SaveObservationToResearchTool.record(from: payload))
                record.agentAttribution = attribution
                return await MainActor.run { [record] in
                    let kept = self.researchModel.observationStore.keep(record)
                    return (kept.record.id, kept.added)
                }
            }, activity: activity),
            RemoveDownloadedFileApplier(remove: { [weak self] id, file in
                guard let self else { throw ProposalApplyError.backendError("app state gone") }
                let found = await MainActor.run {
                    (refusal: self.removalRefusal(id, file),
                     record: self.researchModel.observationStore.record(identifiedBy: id))
                }
                if let why = found.refusal { throw ProposalApplyError.backendError(why) }
                guard let record = found.record else { return }
                if let file {
                    try await self.researchModel.removeFile(named: file, of: record)
                } else {
                    try await self.researchModel.removeFile(record)
                }
            }, activity: activity),
        ]
    }

    /// Why `file` of the record `id` names (nil: its main file) cannot be
    /// removed from this Mac; nil when it can.
    private func removalRefusal(_ id: String, _ file: String?) -> String? {
        let store = researchModel.observationStore
        guard let record = store.record(identifiedBy: id) else { return store.missingRecordWords(id) }
        if let file {
            guard record.keptFile(named: file) == nil else { return nil }
            let names = ([record.mainFile.name] + record.keptFiles.filter { !$0.localPath.isEmpty }.map(\.name))
                .filter { !$0.isEmpty }
            return "\(id) has no file \(file) on this computer\(names.isEmpty ? "" : "; it has \(names.joined(separator: ", "))")"
        }
        return record.hasMainFile ? nil : "\(id) has no file on this computer — nothing to remove"
    }

    /// Refused when it is asked, not once the person approved it.
    func removeDownloadedFileCheck() -> @Sendable (RemoveDownloadedFileTool.Args) async throws -> Void {
        { [weak self] args in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            if let why = await MainActor.run(body: { self.removalRefusal(args.id, args.file) }) {
                throw ToolFailureReason.invalidArgument(why)
            }
        }
    }

    /// A Research file between this Mac and the person's storage: each of
    /// the four as the record's Files section does it.
    func makeResearchFileTransferAppliers(activity: AgentActivityStore) -> [any ProposalApplier] {
        ResearchFileTransferKind.allCases.map { kind in
            ResearchFileTransferApplier(kind: kind.rawValue, run: { [weak self] args in
                guard let self else { throw ProposalApplyError.backendError("app state gone") }
                return try await self.transferResearchFile(kind, args)
            }, activity: activity)
        }
    }

    /// The record and the file an assistant names, or why there is none.
    private func researchFile(_ args: ResearchFileTransferTools.Args) -> Result<(DownloadedObservation, String, KeptFile), ResearchFileMiss> {
        let store = researchModel.observationStore
        guard let record = store.record(identifiedBy: args.id) else {
            return .failure(.init(why: store.missingRecordWords(args.id)))
        }
        guard let name = args.file ?? record.mainKeptFile?.name else {
            let kept = record.allFiles.map(\.name)
            if !kept.isEmpty {
                return .failure(.init(why: "\(args.id) has no main file; name one as file: \(kept.joined(separator: ", "))"))
            }
            return .failure(.init(why: "\(args.id) has no file, on this Mac or in your storage — download_observation fetches it"))
        }
        guard let file = record.anyFile(named: name) else {
            let names = record.allFiles.map(\.name)
            return .failure(.init(why: "\(args.id) has no file \(name)\(names.isEmpty ? "" : "; it has \(names.joined(separator: ", "))")"))
        }
        return .success((record, name, file))
    }

    /// Judges a transfer when an assistant asks for it (plan 44 D): what
    /// cannot be done is refused then, in the transfer's own words.
    func researchFileCheck() -> ResearchFileTransferTools.Check {
        { [weak self] name, args in
            guard let self, let kind = ResearchFileTransferKind(rawValue: name) else {
                throw ToolFailureReason.backendError("\(name) cannot be judged")
            }
            if let why = await MainActor.run(body: { self.researchFileRefusal(kind, args) }) {
                throw ToolFailureReason.invalidArgument(why)
            }
        }
    }

    /// Why `kind` cannot be done to the file `args` names; nil when it can.
    private func researchFileRefusal(_ kind: ResearchFileTransferKind, _ args: ResearchFileTransferTools.Args) -> String? {
        let name: String, file: KeptFile
        switch researchFile(args) {
        case .failure(let miss): return miss.why
        case .success(let found): (_, name, file) = found
        }
        typealias Failure = ResearchFileTransfer.Failure
        let places = file.places
        let refusal: Failure? = switch kind {
        case .send: places.onMac && file.local.exists ? nil : .notOnMac(name)
        case .fetch: places.inStorage ? nil : .notInStorage(name)
        case .removeFromMac: !places.onMac ? .notOnMac(name) : !places.inStorage ? .onlyCopy(name) : nil
        case .removeFromStorage: !places.inStorage ? .notInStorage(name) : !(places.onMac && file.local.exists) ? .onlyCopy(name) : nil
        }
        // Each of the four asks the person's storage.
        return (refusal ?? (researchModel.transfer.storage == nil ? .signedOut : nil))?.errorDescription
    }

    private func transferResearchFile(_ kind: ResearchFileTransferKind, _ args: ResearchFileTransferTools.Args) async throws -> AutoAppliedAck.Extra {
        let record: DownloadedObservation, name: String
        switch researchFile(args) {
        case .failure(let miss): throw ProposalApplyError.backendError(miss.why)
        case .success(let found): (record, name, _) = found
        }
        let transfer = researchModel.transfer
        let updated: DownloadedObservation
        switch kind {
        case .send: updated = try await transfer.send(name, of: record.id)
        case .fetch: updated = try await transfer.fetch(name, of: record.id)
        case .removeFromMac: updated = try await transfer.removeFromMac(name, of: record.id)
        case .removeFromStorage: updated = try await transfer.removeFromStorage(name, of: record.id)
        }
        if researchModel.selectedObservation?.id == updated.id { researchModel.selectedObservation = updated }
        let file = args.file == nil ? updated.mainKeptFile : updated.anyFile(named: name)
        let places = file?.places ?? FilePlaces(onMac: false, inStorage: false)
        let at = kind == .fetch
            ? file.map { DownloadsFolder.displayPath($0.localPath) } : file?.storagePath
        return AutoAppliedAck.Extra(id: updated.id.uuidString, note: "\(file?.name ?? name): places \(places.word)", file: at)
    }

    private nonisolated static func flatten(_ obs: DownloadedObservation, duplicateOf: String? = nil,
                                            note: ObservationNote? = nil) -> DownloadedObservationOut {
        // The file opened once for both.
        let main = obs.mainFile.inspect()
        return DownloadedObservationOut(
            id: obs.id.uuidString,
            publisherID: obs.publisherID,
            collection: obs.collection,
            observationID: obs.observationID,
            targetName: obs.targetName,
            instrument: obs.instrument,
            filter: obs.filter,
            calLevel: obs.calLevel,
            localPath: obs.localPath,
            fileExists: main.exists,
            fileProblem: main.problem?.message,
            fileSize: obs.fileSize,
            downloadedAt: obs.downloadedAt,
            cutout: obs.cutout,
            duplicateOf: duplicateOf,
            files: obs.keptFiles.map {
                FileOut(name: $0.name, localPath: DownloadsFolder.displayPath($0.localPath), fileExists: $0.places.onMac && $0.local.exists,
                        size: $0.size, downloadedAtISO: SharedFormatters.iso8601.string(from: $0.downloadedAt),
                        storagePath: $0.storagePath, places: $0.places.word,
                        fileProblem: $0.places.onMac ? $0.local.problem?.message : nil)
            },
            tags: note?.tags ?? [],
            rating: note?.rating ?? 0,
            storagePath: obs.storagePath
        )
    }
}

extension ObservationStore {
    /// What an assistant is told when `raw` names no record.
    func missingRecordWords(_ raw: String) -> String {
        let hint = likelyID(for: raw).map { " — did you mean \($0.uuidString)?" } ?? ""
        return "no observation \"\(raw)\" in Research\(hint) — list_downloaded_observations gives the ids"
    }

    /// The record `raw` identifies — its id, an id prefix, its publisher id
    /// or its observation id — for an assistant's tool; else the failure it
    /// is told, naming the id it most likely means when one is a digit off
    /// (plan 21 N1: a QA pass typed `475879F9E-…` and read the record as
    /// unopenable, and `open_cube` took no publisher id).
    func recordForTool(_ raw: String) throws -> DownloadedObservation {
        if let record = record(identifiedBy: raw) { return record }
        throw ToolFailureReason.noResearchRecord(raw, likely: likelyID(for: raw))
    }
}

extension ToolFailureReason {
    /// No Research record by `raw`; with `likely`, the id it most likely means.
    static func noResearchRecord(_ raw: String, likely: UUID?) -> ToolFailureReason {
        guard let likely else { return .observationNotFound(id: raw, localPath: nil) }
        return .invalidArgument("no Research record '\(raw)' — did you mean \(likely.uuidString)? list_downloaded_observations gives the ids")
    }
}

/// The four moves of a Research file, by their tools' names.
private enum ResearchFileTransferKind: String, CaseIterable {
    case send = "send_research_file_to_storage"
    case fetch = "get_research_file_from_storage"
    case removeFromMac = "remove_research_file_from_mac"
    case removeFromStorage = "remove_research_file_from_storage"
}

/// Why the file an assistant named is not there.
struct ResearchFileMiss: Error {
    let why: String
}
