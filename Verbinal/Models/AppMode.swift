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
    /// The analyses and their projects, run on CANFAR (plan 69): locked until sign-in.
    case remoteAnalysis
    case aiGuide
    case workflows
    case remoteCompute

    /// Portal, Storage, Remote Compute and Remote Analysis require a CADC session; all other modes are open.
    var requiresAuthentication: Bool {
        switch self {
        case .portal, .storage, .remoteCompute, .remoteAnalysis: return true
        case .landing, .search, .research, .fitsViewer, .cubeViewer, .specViewer, .aiGuide, .workflows: return false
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
        case .remoteAnalysis: return "Remote Analysis"
        case .aiGuide:       return "AI Guide"
        case .workflows:     return "Workflows"
        case .remoteCompute: return "Remote Compute"
        }
    }

    /// Its title on the mode toolbar, in the person's language; nil for the
    /// screens with toolbars of their own (Landing, Portal). Each goes through
    /// String(localized:), or the chrome stays English under a French override.
    var toolbarTitle: String? {
        switch self {
        case .landing, .portal: nil
        case .search: String(localized: "Search")
        case .research: String(localized: "Research")
        case .storage: String(localized: "Storage")
        case .fitsViewer: String(localized: "FITS Viewer")
        case .cubeViewer: String(localized: "Cube Viewer")
        case .specViewer: String(localized: "Spec Viewer")
        case .remoteAnalysis: String(localized: "Remote Analysis")
        case .aiGuide: String(localized: "AI Guide")
        case .remoteCompute: String(localized: "Remote Compute")
        case .workflows: String(localized: "Wf_PageTitle")
        }
    }
}
