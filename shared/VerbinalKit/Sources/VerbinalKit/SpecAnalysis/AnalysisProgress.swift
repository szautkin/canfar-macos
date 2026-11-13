// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Where a run under way is (plan 59 2.5, U7): a run said one line for up to
/// two minutes. An engine says each step as it takes it; whoever waits on
/// the run listens (`AnalysisProgress.report`), and no engine knows who.
public enum AnalysisStep: String, Sendable, Codable, CaseIterable {
    /// Verbinal's analysis code put in the person's home, when it is not there.
    case deploying
    /// The compute image's packages checked, with the run.
    case checking
    /// The sources sent to the run's folder.
    case sending
    /// The compute session started: it was not up.
    case starting
    /// The recipe running on the session.
    case running
    /// The answer and its products read back.
    case reading
}

public enum AnalysisProgress {
    public typealias Report = @Sendable (AnalysisStep) async -> Void

    /// Who hears the steps of the run under way in this task.
    @TaskLocal public static var report: Report?

    /// Says `step` to whoever listens; nothing when no one does.
    public static func say(_ step: AnalysisStep) async {
        await report?(step)
    }
}
