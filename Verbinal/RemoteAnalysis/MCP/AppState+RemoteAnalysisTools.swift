// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Remote Analysis's tools (plan 69 D3), gathered by the app's registry as
/// each tile's are: its projects, the analyses and their environment, and
/// its screen's twins of Spec Viewer's.
extension AppState {
    func makeRemoteAnalysisTools() -> [any AITool] {
        makeSpecProjectTools() + makeProjectMemberTools() + makeComputeEnvTools() + makeAnalysisTools() + makeAnalysisViewTools()
    }

    /// What Remote Analysis's proposals do once the person allows them.
    func makeRemoteAnalysisAppliers(activity: AgentActivityStore) -> [any ProposalApplier] {
        makeSpecProjectAppliers(activity: activity) + makeProjectMemberAppliers(activity: activity)
            + makeComputeEnvAppliers(activity: activity) + makeAnalysisAppliers(activity: activity)
            + makeAnalysisViewAppliers(activity: activity)
    }
}
