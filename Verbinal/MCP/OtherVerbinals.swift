// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import AppKit

/// Another copy of Verbinal running on this Mac (plan 84 D8). QA 83 lost two
/// sessions to one: Restart Now relaunched Verbinal outside Xcode, Run
/// started the new build beside it, and the assistant's bridge stayed with
/// the old copy. Settings ▸ AI Agent ▸ Diagnostics and describe_app say so.
struct OtherVerbinal: Encodable, Sendable, Equatable {
    let pid: Int32
    /// When it started, ISO 8601; nil when macOS does not say.
    let since: String?
    /// The app it runs from.
    let path: String
}

enum OtherVerbinals {
    /// A running app, as macOS lists it.
    struct Running {
        let pid: pid_t
        let launched: Date?
        let path: String?
        /// An app with windows, not a helper.
        let regular: Bool
    }

    /// The other copies running now, oldest first; nil when there is none.
    /// The bridges (`Verbinal mcp`) are not apps macOS lists.
    static func now() -> [OtherVerbinal]? {
        guard let id = Bundle.main.bundleIdentifier else { return nil }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { !$0.isTerminated }.map {
            Running(pid: $0.processIdentifier, launched: $0.launchDate, path: $0.bundleURL?.path,
                    regular: $0.activationPolicy == .regular)
        }
        return others(running, me: ProcessInfo.processInfo.processIdentifier)
    }

    static func others(_ running: [Running], me: pid_t) -> [OtherVerbinal]? {
        let others = running.filter { $0.pid != me && $0.regular }
            .sorted { ($0.launched ?? .distantPast) < ($1.launched ?? .distantPast) }
            .map { OtherVerbinal(pid: $0.pid, since: $0.launched?.ISO8601Format(), path: $0.path ?? "") }
        return others.isEmpty ? nil : others
    }

    /// Settings ▸ AI Agent ▸ Diagnostics, in words.
    static func warning(_ others: [OtherVerbinal]) -> String {
        let since = others.compactMap { $0.since.flatMap { try? Date($0, strategy: .iso8601) } }.first
            .map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "—"
        return String(localized: "Another Verbinal is running, since \(since): an assistant may reach it instead of this one. Quit it (⌘Q in its window), then reconnect the assistant.")
    }
}
#endif
