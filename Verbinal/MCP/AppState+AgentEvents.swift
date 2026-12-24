// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import VerbinalKit

/// What assistants are told of the window, Settings, the network and an idle end coming (plan 96
/// tier 4): the sources that are the app's state rather than a model's work.
extension AppState {
    /// How often the app looks for a session's idle end coming.
    static let endingLook: Duration = .seconds(30)

    /// Tells what changes on the screen, in Settings and on the network as it changes, and an idle end
    /// coming, looked for every `endingLook`.
    func watchForAgentEvents() {
        watchSurface()
        surfaceWatch.window?.stop()
        surfaceWatch.window = WindowWatch(read: { AXElementSource.windowState }) { state in
            AppHappenings.shared.notify(.windowChanged(state))
        }
        surfaceWatch.window?.start()
        surfaceWatch.ending?.cancel()
        surfaceWatch.ending = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: Self.endingLook) } catch { return }
                guard let self else { return }
                for (session, left) in self.sessionApprovals.endingSoon() {
                    AppHappenings.shared.notify(.sessionEnding(session: session, secondsLeft: left))
                }
            }
        }
    }

    /// What the window shows and Settings say now.
    var surface: AppSurface {
        AppSurface(mode: currentMode,
                   tabs: [.fits: fitsTabHost.tabs.map { $0.isBlank ? nil : $0.id },
                          .cube: cubeTabHost.tabs.map { $0.isBlank ? nil : $0.id }],
                   online: networkPath.connectivity == .unknown ? nil : networkPath.connectivity == .satisfied,
                   interface: "\(networkPath.interface)",
                   // Kind by kind, in one order: a dictionary's own words differ between equal ones.
                   settings: [.aiAgent: "\(ChangeKind.allCases.map(agentsService.permissions.allows)) \(sessionApprovals.idleMinutes)",
                              .aiCompute: "\(remoteCompute.current)"])
    }

    /// Tells what moved since the surface was last read, and reads it again at its next change.
    private func watchSurface() {
        let now = withObservationTracking { surface } onChange: { [weak self] in
            Task { @MainActor in self?.watchSurface() }
        }
        for happening in now.moves(from: surfaceWatch.told) { AppHappenings.shared.notify(happening) }
        surfaceWatch.told = now
    }
}
