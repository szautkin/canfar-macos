// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

enum AppMode: String, CaseIterable, Equatable {
    case landing
    case search
    case portal
    case research
    case storage
    case fitsViewer
    case cubeViewer
    /// Spectra, photometry and SEDs (plan 55). Open to everyone, like the viewers.
    case specViewer
    case aiGuide
    case workflows
    case remoteCompute

    /// Portal, Storage and Remote Compute require a CADC session; all other modes are open.
    var requiresAuthentication: Bool {
        switch self {
        case .portal, .storage, .remoteCompute: return true
        default: return false
        }
    }

    /// The mode's name for agents — `navigate_to`, `get_current_view`.
    var key: String { rawValue }

    init?(key: String) { self.init(rawValue: key) }

    /// Its title as an agent reads it.
    var title: String {
        switch self {
        case .landing:       return "Landing"
        case .search:        return "Search"
        case .research:      return "Research"
        case .portal:        return "Portal"
        case .storage:       return "Storage"
        case .fitsViewer:    return "FITS Viewer"
        case .cubeViewer:    return "Cube Viewer"
        case .specViewer:    return "Spec Viewer"
        case .aiGuide:       return "AI Guide"
        case .workflows:     return "Workflows"
        case .remoteCompute: return "Remote Compute"
        }
    }
}
