// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// What the analyses need of the app (plan 55 tier 2): the one runner over
/// Verbinal's catalogue, with the CANFAR engine on Remote Compute. The
/// viewer and the tools know only the runner.
extension AppState {
    func makeAnalysisRunner() -> AnalysisRunner {
        let files = VOSpaceBrowserService(network: network, endpoints: liveEndpoints)
        let canfar = CanfarEngine(
            compute: remoteCompute, files: files,
            deployer: AnalysisPackage.bundled().map { AnalysisDeployer(files: files, package: $0) },
            username: { [weak self] in self?.username ?? "" },
            workplace: { [weak self] in self?.analysisWorkplace ?? .mac },
            spectra: { [weak self] input in
                guard let spectrum = self?.analysisSpectrum(input) else {
                    throw AnalysisFailure.invalidInput(input: "sources", why: "\(input.name) is not open in Spec Viewer.")
                }
                return spectrum
            },
            products: { [weak self] path, data in
                guard let self else { return }
                try await self.specViewer.projects.writeFile(data, path)
            })
        return AnalysisRunner(catalog: .standard, engines: [canfar], cache: ProjectRunLog(projects: specViewer.projects))
    }

    /// Where a CANFAR run's folder goes: the open project's, when it is kept
    /// in storage; else a scratch folder of its own (D4), for one on the Mac.
    var analysisWorkplace: CanfarEngine.Workplace {
        guard let open = specViewer.projects.open, open.entry.place == .storage else { return .mac }
        return .storage("\(StorageProjectPlace.folder)/\(open.entry.name)")
    }

    /// The spectrum the viewer reads for `input`: its source by identity,
    /// and the spectrum chosen of the ones it offers.
    func analysisSpectrum(_ input: AnalysisInput) -> Spectrum1D? {
        let matches = specViewer.sources.filter { $0.identity == input.identity }
        let source = matches.first { input.choice == nil || $0.chosen == input.choice } ?? matches.first
        guard let source else { return nil }
        if let choice = input.choice { return source.choices.first { $0.id == choice }?.spectrum ?? source.spectrum }
        return source.spectrum
    }
}
