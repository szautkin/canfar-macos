// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Whether a launch leaves its size to the platform or asks for one. Kept
/// and told as its raw value; one this build does not know reads as Flexible.
enum ResourceType: String, Codable, CaseIterable, Sendable {
    case flexible, fixed

    init(from decoder: any Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .flexible
    }

    var title: String {
        switch self {
        case .flexible: String(localized: "Flexible")
        case .fixed: String(localized: "Fixed")
        }
    }
}

struct RecentLaunch: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var name: String = ""
    var type: String = ""
    var image: String = ""
    var imageLabel: String = ""
    var project: String = ""
    var resourceType: ResourceType = .flexible
    var cores: Int = 0
    var ram: Int = 0
    var gpus: Int = 0
    var launchedAt: Date = Date()
    /// Stamp set when an MCP-connected agent proposed the launch and
    /// the user applied it. `nil` for user-initiated launches via the
    /// in-app UI.
    var agentAttribution: AgentAttribution?

    /// The project it launched from — as recorded, else read from its image
    /// (an assistant's launches, and older ones, recorded none: QA L7).
    var imageProject: String { project.isEmpty ? ImageParser.project(of: image) : project }
}
