// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

#if os(macOS)
/// An observation's spectra, from Search (plan 55 tier 1.5): which of its
/// files hold one, from their headers read where they are; and one opened in
/// Spec Viewer, kept in Research first as the Files tab keeps a file.
extension ResearchModel {
    /// The files of `observation` — of the plane `publisherID` names, else
    /// its spectra — and what each holds.
    func spectrumFiles(of observation: CAOM2Observation, publisherID: String) async -> [PlaneSpectra.File] {
        await downloadService.spectrumFiles(in: observation, productID: PublisherID(publisherID)?.productID ?? "")
    }

    /// Opens `file` in Spec Viewer: the copy Research keeps, else downloaded
    /// into the record of the observation `details` describes — a new one
    /// when Research does not keep it yet.
    func openInSpecViewer(_ file: PlaneSpectra.File, of details: DownloadedObservation) async throws {
        // One deleted since is fetched again; one on its way is refused by name.
        if case .kept(let kept) = files.state(of: file.name, publisherID: details.publisherID), kept.local.exists,
           let record = observationStore.whole(publisherID: details.publisherID) {
            open(kept, of: record, in: .spec)
            return
        }
        let (record, kept) = try await files.download(.artifact(uri: file.artifact.uri), for: details)
        open(kept, of: record, in: .spec)
    }
}
#endif
