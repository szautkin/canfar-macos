// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

extension AppState {
    /// Remote Compute's service: the runs it keeps, the images sessions ran
    /// on — filled from the runs the first time, so those used before show
    /// at once — and the session's image, size and registry from Settings ▸
    /// AI Compute.
    func makeRemoteCompute() -> RemoteComputeService {
        let runs = ComputeRunStore()
        let images = ComputeImageHistory(seed: {
            runs.runs.compactMap { run in run.image.map { (image: $0, at: run.submittedAt) } }
        })
        return RemoteComputeService(
            runs: runs,
            images: images,
            sessions: sessionService,
            files: makeVOSpaceBrowser(),
            username: { [weak self] in self?.username ?? "" },
            configuration: { [weak self] in
                let settings = self?.aiComputeSettings.settings
                return RemoteComputeService.Configuration(
                    image: settings?.image ?? "",
                    cores: settings?.cores ?? RunCodeContract.defaultCores, ram: settings?.ram ?? RunCodeContract.defaultRam)
            },
            registryAuth: { [weak self] in self?.aiComputeSettings.registryCredentials() })
    }

    /// A client of the person's VOSpace, at the services as they are now.
    func makeVOSpaceBrowser() -> VOSpaceBrowserService {
        VOSpaceBrowserService(network: network, endpoints: liveEndpoints)
    }
}
