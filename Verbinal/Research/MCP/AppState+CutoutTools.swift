// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Cutouts for agents: the options, and a cutout downloaded into Research.
extension AppState {

    /// The ways an observation's files can be cut, and — when there are
    /// none — why.
    func cutoutSources(publisherID: String) async -> (sources: [any CutoutSource], problems: [String]) {
        await researchModel.cutoutSources(publisherID: publisherID)
    }

    func makeGetCutoutOptionsTool() -> GetCutoutOptionsTool {
        GetCutoutOptionsTool(options: { [weak self] publisherID in
            guard let self else { return CutoutOptionsOutput.from(publisherId: publisherID, sources: [], hints: nil, problems: []) }
            let (sources, problems) = await self.cutoutSources(publisherID: publisherID)
            let hints = await MainActor.run { self.searchModel.cutoutHints }
            return CutoutOptionsOutput.from(publisherId: publisherID, sources: sources, hints: hints, problems: problems)
        })
    }

    func makeDownloadCutoutTool() -> DownloadCutoutTool {
        DownloadCutoutTool(sources: { [weak self] publisherID in
            await self?.cutoutSources(publisherID: publisherID).sources ?? []
        })
    }

    func makeShowCutoutEditorTool() -> ShowCutoutEditorTool {
        ShowCutoutEditorTool(show: { [weak self] args in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            let pid = args.publisherId.trimmingCharacters(in: .whitespacesAndNewlines)
            // CADC first: the region is set against the file it names, and a file is chosen, not guessed.
            let (sources, problems) = await self.cutoutSources(publisherID: pid)
            guard !sources.isEmpty else {
                return CutoutEditorShown(shown: false, artifactId: nil, summary: nil, errors: [], warnings: [],
                                         estimatedBytes: nil, message: ([CutoutOptionsOutput.noneCanBeCut] + problems).joined(separator: " — "))
            }
            let hints = await MainActor.run { self.searchModel.cutoutHints }
            let initial: CutoutSpec? = args.asksAnything || args.artifactId != nil || args.cutBy != nil
                ? try { let source = try args.pickSource(sources)
                        return args.asksAnything ? try args.spec(for: source) : source.suggest(hints) }()
                : nil
            return await MainActor.run {
                let editor = CutoutEditorModel(publisherID: pid, details: self.observationDetails(publisherID: pid),
                                               sources: { [research = self.researchModel] in await research.cutoutSources(publisherID: pid) },
                                               hints: hints, initial: initial)
                editor.present(sources: sources, problems: problems)
                self.cutoutEditor = editor
                self.noteLive("show_cutout_editor", "Opened the cutout editor on \(pid)")
                let now = editor.evaluation
                return CutoutEditorShown(shown: true, artifactId: editor.source?.file.artifactID, summary: (try? now.spec.get())?.summary,
                                         errors: now.check?.errors.map(\.message) ?? [],
                                         warnings: now.check?.warnings.map(\.message) ?? [],
                                         estimatedBytes: now.estimatedBytes, message: nil)
            }
        })
    }

    func makeCutoutAppliers(activity: AgentActivityStore) -> [any ProposalApplier] {
        [
            DownloadCutoutApplier(download: { [weak self] payload, attribution in
                guard let self else { throw ProposalApplyError.backendError("app state gone") }
                let (maker, downloads) = await MainActor.run {
                    (self.researchModel.cutoutMaker(for: payload.spec.cutBy), self.researchModel.downloadService)
                }
                let files = try await maker.make(publisherID: payload.publisherId, spec: payload.spec)
                let placed: DownloadPlacement.Placed
                do {
                    placed = try await DownloadPlacement.place(files.cutout, named: payload.spec.fileName, downloads: downloads)
                } catch {
                    await self.researchModel.discardCompanions(files.companions)
                    throw error
                }
                return await MainActor.run {
                    let research = self.researchModel
                    // Companions go beside it, named by the same key.
                    let places = research.placeCompanions(files.companions, beside: URL(fileURLWithPath: placed.localPath))
                    var record = self.observationDetails(publisherID: payload.publisherId)
                    record.id = UUID()
                    record.cutout = payload.spec
                    record.localPath = placed.localPath
                    record.fileSize = placed.size
                    record.bookmarkData = placed.bookmark
                    record.downloadedAt = Date()
                    record.agentAttribution = attribution
                    let kept = DownloadObservationApplier.keep(record, in: research.observationStore)
                    if let stored = research.observationStore.observation(id: kept.id) { research.completeFromArchive(stored) }
                    var notes: [String] = []
                    if !places.elsewhere.isEmpty { notes.append("\(places.elsewhere.joined(separator: ", ")) saved in Downloads") }
                    if !places.lost.isEmpty { notes.append("\(places.lost.joined(separator: ", ")) could not be saved") }
                    return (kept.id, kept.found, notes.isEmpty ? nil : notes.joined(separator: " — "))
                }
            }, activity: activity),
        ]
    }

    /// An observation's details for a new Research record, without its
    /// file: Research's own record of it, else the search row, else what its
    /// publisher ID says (`fallback` when given).
    @MainActor
    func observationDetails(publisherID: String, fallback: DownloadedObservation? = nil) -> DownloadedObservation {
        if let kept = researchModel.observationStore.whole(publisherID: publisherID) { return kept.withoutFile() }
        let results = searchModel.resultsModel
        if let row = results.result(publisherID: publisherID) {
            return DownloadedObservation.from(result: row, columns: results.columns, localPath: "")
        }
        return fallback ?? SaveObservationToResearchTool.record(from: .init(publisherId: publisherID))
    }

    /// A new record's details for what a request `described`: Research's
    /// own record of the plane, else the search row, else the description —
    /// then corrected and completed from the archive's record of the plane
    /// (``ResearchRecordDetails``), when it answers within 20 seconds.
    func researchRecord(describing described: DownloadedObservation, caom2: CAOM2Service) async -> DownloadedObservation {
        let known = observationDetails(publisherID: described.publisherID, fallback: described)
        let archive = await caom2.observation(publisherID: described.publisherID, within: 20)
        return ResearchRecordDetails.completing(known, from: archive, endpoints: endpoints)
    }
}
