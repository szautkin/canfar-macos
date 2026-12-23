// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

#if os(macOS)
/// Open in Spec Viewer, on a spectrum product's detail (plan 55 tier 1.5).
/// Which of its files is the spectrum is read from their headers as the
/// detail opens — the `_x1d`, not the `_flt` beside it of the same
/// `productType`. One: a button; several: a menu naming each; none: off,
/// and its help says why. Pressing keeps the file in Research, then opens it.
struct SearchSpectrumButton: View {
    let model: ObservationDetailModel
    let research: ResearchModel
    /// The record the file joins when Research does not keep the observation.
    let details: () -> DownloadedObservation
    /// What happened, said under the detail's buttons.
    let report: (_ message: String, _ isError: Bool) -> Void

    @State private var found: Phase<[PlaneSpectra.File]> = .idle
    @State private var opening: String?

    /// A spectrum product: the row says so, or the plane it names does.
    static func isSpectrum(_ model: ObservationDetailModel) -> Bool {
        if model.columns.value(in: model.result, forID: "datatype").lowercased() == "spectrum" { return true }
        guard let caom2 = model.caom2 else { return false }
        let productID = PublisherID(model.publisherID)?.productID ?? ""
        return PlaneSpectra.planes(of: caom2, productID: productID).contains { $0.dataProductType?.lowercased() == "spectrum" }
    }

    var body: some View {
        let spectra = found.value?.filter(\.isSpectrum) ?? []
        Group {
            if spectra.count > 1 {
                Menu {
                    ForEach(spectra, id: \.artifact.uri) { file in
                        Button(file.name) { open(file) }
                    }
                } label: { label }
                .fixedSize()
            } else {
                Button { spectra.first.map(open) } label: { label }
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(spectra.isEmpty || opening != nil)
        .help(Text(help(spectra)))
        .pointable("search.openInSpecViewer")
        .task(id: model.caom2 != nil) { await find() }
    }

    private var label: some View {
        HStack(spacing: 4) {
            if found.isWorking || opening != nil { ProgressView().controlSize(.small) }
            Label("Open in Spec Viewer", systemImage: "chart.xyaxis.line")
        }
    }

    private func help(_ spectra: [PlaneSpectra.File]) -> String {
        if let opening { return String(localized: "Opening \(opening)…") }
        // The observation's record did not load (sign-in, say): that, not "finding".
        if let problem = model.load.problem { return problem.message }
        if found.value == nil {
            return String(localized: "Finding which of its files is the spectrum, from their headers…")
        }
        if spectra.isEmpty { return String(localized: "None of its files is a spectrum Spec Viewer reads: their headers say so") }
        return spectra.count == 1
            ? String(localized: "Keeps \(spectra[0].name) in Research, and opens it in Spec Viewer")
            : String(localized: "Its files that are spectra: keeps the one you choose in Research, and opens it in Spec Viewer")
    }

    private func find() async {
        guard let caom2 = model.caom2, found.value == nil, !found.isWorking else { return }
        let attempt = found.begin()
        let files = await research.spectrumFiles(of: caom2, publisherID: model.publisherID)
        // Cut short by the sheet closing: unread files are not "no spectrum".
        if Task.isCancelled {
            found = .idle
        } else {
            found.finish(attempt, with: .success(files))
        }
    }

    private func open(_ file: PlaneSpectra.File) {
        opening = file.name
        Task {
            do {
                try await research.openInSpecViewer(file, of: details())
                report(String(localized: "\(file.name) opened in Spec Viewer, kept in Research"), false)
            } catch {
                report(String(localized: "\(file.name) was not opened: \(Problem(error).message)"), true)
            }
            opening = nil
        }
    }
}
#endif
