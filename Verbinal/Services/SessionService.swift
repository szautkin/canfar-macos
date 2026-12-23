// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os.log
import VerbinalKit

private let listingLogger = Logger(subsystem: "com.codebg.Verbinal", category: "SessionListing")

/// Decodes an element or returns nil on failure, saying why in the log,
/// allowing the rest of the array to decode successfully.
private struct SafeDecodable<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws {
        do {
            value = try T(from: decoder)
        } catch {
            value = nil
            // A session left out here is not listed, and reads as ended.
            listingLogger.warning("a listed session was not read: \(String(describing: error), privacy: .public)")
        }
    }
}

/// Abstraction over the session-launch call so view models that depend on it
/// can be unit-tested with a stub (SessionService is `final`, so it can't be
/// subclassed). SessionService is the production conformer.
protocol SessionLaunching: Sendable {
    func launchSession(_ params: SessionLaunchParams) async throws -> String?
}

final class SessionService: SessionLaunching {
    private let network: NetworkClient
    /// Where the services are, read on each request (plan 53 A2).
    private let endpointsSource: any EndpointsSource
    private var endpoints: APIEndpoints { endpointsSource.current }
    /// Where each change to the person's sessions is recorded — here, where
    /// every launch, delete and renewal is made, whoever asks (plan 23 C).
    private let changes: ChangeLog

    /// How a delete is checked: the listing asked this many times, this far
    /// apart, until the session is gone or going.
    private let confirmation: (attempts: Int, interval: Duration)

    init(network: NetworkClient, endpoints: any EndpointsSource = APIEndpoints(), changes: ChangeLog = .shared,
         confirmation: (attempts: Int, interval: Duration) = (5, .seconds(1))) {
        self.network = network
        self.endpointsSource = endpoints
        self.changes = changes
        self.confirmation = confirmation
    }

    /// Excluded session types — these are handled by their own dedicated modules.
    static let excludedTypes: Set<String> = ["headless", "desktop-app"]

    /// Fetches interactive sessions only, excluding headless/desktop-app entries.
    func getSessions() async throws -> [Session] {
        let (data, _) = try await network.get(endpoints.sessionsURL, accept: "application/json")
        return try Self.interactive(data)
    }

    /// The interactive sessions and the desktops' apps, from one listing.
    func sessionsAndApps() async throws -> (sessions: [Session], apps: [ListedSession]) {
        let (data, _) = try await network.get(endpoints.sessionsURL, accept: "application/json")
        return (try Self.interactive(data), try Self.everything(data).filter(\.isDesktopApp))
    }

    private static func interactive(_ data: Data) throws -> [Session] {
        let containers = try JSONDecoder().decode([SafeDecodable<SkahaSessionResponse>].self, from: data)
        return containers
            .compactMap(\.value)
            .filter { !excludedTypes.contains($0.type.lowercased()) }
            .map { Session(from: $0) }
    }

    /// Everything the platform lists, of any type — headless and desktop
    /// apps included — to tell a session from a typo (QA N20), and a desktop
    /// app by its `appid`.
    func listing() async throws -> [ListedSession] {
        let (data, _) = try await network.get(endpoints.sessionsURL, accept: "application/json")
        return try Self.everything(data)
    }

    private static func everything(_ data: Data) throws -> [ListedSession] {
        try JSONDecoder().decode([SafeDecodable<ListedSession>].self, from: data).compactMap(\.value)
    }

    /// A desktop's apps, as the platform lists them.
    func desktopApps() async throws -> [ListedSession] {
        try await listing().filter(\.isDesktopApp)
    }

    private static let defaultRegistry = "images.canfar.net"

    /// `image` as a launch names it: with the default registry when it names none. Images are
    /// compared by this, so "project/name:1" and the session's own reference are one image.
    static func imageReference(_ image: String) -> String {
        let image = image.trimmingCharacters(in: .whitespacesAndNewlines)
        let firstComponent = image.split(separator: "/").first.map(String.init) ?? ""
        // "localhost" or a ":port" names a registry only before a "/": alone, ":" is a tag.
        let namesRegistry = firstComponent.contains(".")
            || (image.contains("/") && (firstComponent.contains(":") || firstComponent == "localhost"))
        return image.isEmpty || namesRegistry ? image : "\(defaultRegistry)/\(image)"
    }

    /// Launches a new session. Returns the session ID on success.
    func launchSession(_ params: SessionLaunchParams) async throws -> String? {
        // Ensure image has the registry prefix (API requires it)
        let image = Self.imageReference(params.image)
        return try await changes.run("launch_session", "\(params.type) session \(params.name) (\(image))") {
            try await post(params, image: image)
        }
    }

    private func post(_ params: SessionLaunchParams, image: String) async throws -> String? {

        var formData: [String: String] = [
            "name": params.name,
            "image": image,
            "type": params.type
        ]

        // Fixed: send resourceType=custom + cores/ram/gpus
        // Flexible: send resourceType=shared only (server uses defaults)
        if params.cores > 0 {
            formData["resourceType"] = "custom"
            formData["cores"] = String(params.cores)
            formData["ram"] = String(params.ram)
            if params.gpus > 0 { formData["gpus"] = String(params.gpus) }
        } else {
            formData["resourceType"] = "shared"
        }
        if let cmd = params.cmd, !cmd.isEmpty { formData["cmd"] = cmd }

        // Build custom headers for registry auth
        var headers: [String: String]?
        if let regUser = params.registryUsername,
           let regSecret = params.registrySecret,
           !regUser.isEmpty, !regSecret.isEmpty {
            let credentials = "\(regUser):\(regSecret)"
            if let data = credentials.data(using: .utf8) {
                let encoded = data.base64EncodedString()
                headers = ["x-skaha-registry-auth": encoded]
            }
        }

        let (data, _) = try await network.post(
            endpoints.sessionsURL,
            formData: formData,
            headers: headers,
            timeout: RequestTimeout.launch
        )

        // Response can be JSON array ["sessionId"] or plain text
        let responseText = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if responseText.hasPrefix("[") {
            // JSON array
            if let ids = try? JSONDecoder().decode([String].self, from: data) {
                return ids.first
            }
        }

        return responseText.isEmpty ? nil : responseText
    }

    /// Ends a session, whatever its type. Skaha's session delete leaves a
    /// desktop's apps running, so they go first, each by its own delete;
    /// then the session — unless only apps are listed under the id. The
    /// listing is asked after, since Skaha answers a delete it could not
    /// make as it does one it made.
    func deleteSession(id: String) async throws {
        try await changes.run("delete_session", "session \(id)") {
            let listed = try await listing().filter { $0.id == id }
            for app in listed.filter(\.isDesktopApp) {
                guard let appID = app.appid else { continue }
                try await stopApp(session: id, app: appID, name: app.name)
            }
            if listed.isEmpty || listed.contains(where: { !$0.isDesktopApp }) {
                _ = try await network.delete(endpoints.sessionURL(id))
            }
            try await confirmEnded("session \(id)") { $0.id == id }
        }
    }

    /// Stops one desktop app — Skaha's session delete cannot.
    func deleteDesktopApp(session: String, app: String) async throws {
        let name = try? await listing().first { $0.id == session && $0.appid == app }?.name
        try await stopApp(session: session, app: app, name: name ?? nil)
    }

    private func stopApp(session: String, app: String, name: String?) async throws {
        let what = "desktop app \(name.map { "\($0) " } ?? "")(\(app)) of session \(session)"
        try await changes.run("delete_desktop_app", what) {
            _ = try await network.delete(endpoints.desktopAppURL(session, app))
            try await confirmEnded(what) { $0.id == session && $0.appid == app }
        }
    }

    /// Asks the listing until nothing `matching` still runs; throws when it
    /// does after the last ask.
    private func confirmEnded(_ what: String, matching: (ListedSession) -> Bool) async throws {
        let attempts = max(1, confirmation.attempts)
        for attempt in 1...attempts {
            let running = try await listing().filter { matching($0) && !$0.isEnding }
            guard let still = running.first else { return }
            if attempt == attempts {
                throw SessionStillRunning(what: what, status: still.status ?? "listed")
            }
            try await Task.sleep(for: confirmation.interval)
        }
    }

    /// Renews/extends a session by ID.
    func renewSession(id: String) async throws {
        try await changes.run("renew_session", "session \(id)") {
            _ = try await network.post(endpoints.sessionRenewURL(id), formData: [:])
        }
    }

    /// Fetches Kubernetes events for a session.
    func getSessionEvents(id: String) async throws -> String {
        try await network.getText(endpoints.sessionEventsURL(id))
    }

    /// Fetches container logs for a session.
    func getSessionLogs(id: String) async throws -> String {
        try await network.getText(endpoints.sessionLogsURL(id))
    }

    /// Fetches platform stats.
    func getStats() async throws -> SkahaStatsResponse {
        try await network.getJSON(endpoints.statsURL, type: SkahaStatsResponse.self)
    }
}
