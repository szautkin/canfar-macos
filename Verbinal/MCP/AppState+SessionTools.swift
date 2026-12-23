// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import Foundation
import VerbinalKit

extension AppState.LaunchFormTab {
    /// The tab a catalogue image goes to with no type chosen: Headless for a
    /// headless-only image, Standard for any other. The form and
    /// show_launch_form's answer both read it: the answer said the tab the
    /// form was on before, "headless", while it showed Standard (QA 79, 79-K-1).
    static func forImage(types: [String]) -> AppState.LaunchFormTab {
        let types = types.map { $0.lowercased() }
        return types.contains("headless") && !types.contains { $0 != "headless" } ? .headless : .standard
    }
}

/// Sessions, headless jobs, recent launches, and platform load / quota.
extension AppState {
    // MARK: - Sessions

    func makeListSessionsTool() -> ListSessionsTool {
        let service = sessionService
        return ListSessionsTool(fetch: {
            let listed = try await service.sessionsAndApps()
            return (listed.sessions.map(Self.flatten), listed.apps)
        })
    }

    func makeGetSessionTool() -> GetSessionTool {
        let service = sessionService
        return GetSessionTool(fetchAll: flattenedSessions, events: { id in try await service.getSessionEvents(id: id) })
    }

    private var flattenedSessions: @Sendable () async throws -> [SessionOut] {
        let service = sessionService
        return { try await service.getSessions().map(Self.flatten) }
    }

    /// The session `id` as CANFAR lists it now, of any type — a headless job
    /// too, which delete_session ends — live, ended, or not there.
    func sessionLookup(_ id: String) async -> DeleteSessionTool.Lookup {
        guard let listed = try? await sessionService.listing() else { return .unknown }
        let matches = listed.filter { $0.id == id }
        guard !matches.isEmpty else { return .notListed }
        // A desktop's apps share its id: the desktop's own entry says what it is.
        guard let session = matches.first(where: { !$0.isDesktopApp }) else { return .live }
        let status = session.status ?? ""
        return SessionLife.hasEnded(status) ? .ended(status: status, expired: SessionLife.isExpired(session.expiryTime ?? "")) : .live
    }

    func makeListSessionImagesTool() -> ListSessionImagesTool {
        // The user-scoped Skaha catalogue with the images the person
        // added from the registry. Returning the raw (id, types) tuples
        // keeps the tool's Output struct decoupled from the model layer.
        ListSessionImagesTool(fetch: { [weak self] in
            guard let self else { throw ToolFailureReason.backendError("appState gone") }
            return try await self.catalogueImages().map { (id: $0.id, types: $0.types) }
        })
    }

    // MARK: - Sessions parity (events, logs, connect)

    func makeGetSessionEventsTool() -> GetSessionEventsTool {
        let service = self.sessionService
        return GetSessionEventsTool(fetch: { id in
            try await service.getSessionEvents(id: id)
        })
    }

    func makeGetSessionLogsTool() -> GetSessionLogsTool {
        let service = self.sessionService
        return GetSessionLogsTool(fetch: { id in
            try await service.getSessionLogs(id: id)
        })
    }

    func makeOpenSessionTool() -> OpenSessionTool {
        let service = self.sessionService
        let activity = agentsService.activityStore
        return OpenSessionTool(open: { id in
            let sessions: [Session]
            do {
                sessions = try await service.getSessions()
            } catch {
                return .failed(SessionFailure.reason(error, doing: "Could not list sessions"))
            }
            guard let session = sessions.first(where: { $0.id == id }) else {
                return .failed(.unknownTarget("No session with id '\(id)'"))
            }
            guard session.isRunning else {
                return .rejected("Session '\(id)' is \(session.status), not Running")
            }
            guard let url = Self.browserURL(session.connectUrl) else {
                return .failed(.backendError("Session '\(id)' has no valid connect URL"))
            }
            return await MainActor.run {
                guard NSWorkspace.shared.open(url) else {
                    return .failed(.backendError("The browser did not open session '\(id)'"))
                }
                activity.append(.live(
                    kind: "open_session",
                    summary: "Opened session '\(session.sessionName)' in the browser",
                    origin: .external(clientID: "open_session")))
                return .opened(url.absoluteString)
            }
        })
    }

    /// A connect address the browser may be given: a web one. Any other
    /// scheme would open a file or another app.
    nonisolated static func browserURL(_ address: String) -> URL? {
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http", url.host()?.isEmpty == false else { return nil }
        return url
    }

    /// Whether CANFAR lists the job now; nil when it cannot say (plan 30 J1).
    nonisolated static func isListed(_ id: String, _ service: HeadlessService) async -> Bool? {
        guard let jobs = try? await service.getHeadlessJobs() else { return nil }
        return jobs.contains { $0.id == id }
    }

    // MARK: - Recent launches

    func makeListRecentLaunchesTool(store: RecentLaunchStore) -> ListRecentLaunchesTool {
        ListRecentLaunchesTool(snapshot: { @MainActor in
            store.launches.map {
                RecentLaunchOut(
                    id: $0.id.uuidString, name: $0.name, type: $0.type,
                    image: $0.image, project: $0.imageProject,
                    resourceType: $0.resourceType,
                    cores: $0.cores, ram: $0.ram, gpus: $0.gpus,
                    launchedAt: $0.launchedAt
                )
            }
        })
    }

    // Pure data-shape transform — no actor state. `nonisolated`
    // lets it be passed to `map` from any context, closing the
    // "@MainActor function value losing global actor" warnings
    // at every map call site that used to require a MainActor hop.
    private nonisolated static func flatten(_ s: Session) -> SessionOut {
        SessionOut(
            id: s.id, name: s.sessionName, type: s.sessionType,
            status: s.status, image: s.containerImage,
            connectURL: s.connectUrl,
            startedTime: s.startedTime, expiresTime: s.expiresTime,
            memoryAllocated: s.ramGiven, memoryUsage: s.memoryUsage,
            cpuAllocated: s.coresGiven, cpuUsage: s.cpuUsage,
            gpuAllocated: s.gpuAllocated
        )
    }

    // MARK: - Platform & quota reads

    func makeGetPlatformLoadTool() -> GetPlatformLoadTool {
        let service = platformService
        return GetPlatformLoadTool(fetch: { GetPlatformLoadTool.Output(stats: try await service.getStats()) })
    }

    // MARK: - The launch form

    func makeShowLaunchFormTool() -> ShowLaunchFormTool {
        ShowLaunchFormTool(show: { [weak self] args in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            return try await MainActor.run {
                if args.close == true {
                    self.launchFormPresented = false
                    return LaunchFormShown(shown: false, tab: nil, image: nil, imageSource: nil)
                }
                guard self.isAuthenticated else {
                    throw ToolFailureReason.notOpen("the Portal needs the person signed in to CANFAR")
                }
                let trimmed = args.image?.trimmingCharacters(in: .whitespacesAndNewlines)
                let image = trimmed?.isEmpty == false ? trimmed : nil
                let tab = args.tab.flatMap { ShowLaunchFormTool.tabs[$0.lowercased()] }
                let match = image.flatMap { id in self.canfarImagesModel?.allImages.first { $0.id == id } }
                let inCatalogue = image.map { _ in match != nil }
                // Where the form puts the image, as it does: a catalogue one by its types, any other on Advanced.
                let byImage = image.map { _ in match.map { LaunchFormTab.forImage(types: $0.types) } ?? .advanced }
                let resources = LaunchResources(type: args.resources.flatMap { ResourceType(rawValue: $0.lowercased()) },
                                                cores: args.cores, ram: args.ram, gpus: args.gpus)
                // The tab it shows judges the GPUs: Standard one, Advanced the options (plan 42).
                let shows = tab ?? byImage ?? self.launchFormTab
                // What the Portal offers is known once its form is; what contradicts itself, always.
                if let refusal = SessionLaunchModel.contradiction(resources)
                    ?? self.sessionLaunchModelForTools?.refusal(resources, tab: shows == .standard ? .standard : .advanced) {
                    throw ToolFailureReason.invalidArgument(refusal)
                }
                self.navigateTo(.portal)
                self.launchFormRequest = LaunchFormRequest(tab: tab, image: image, resources: resources)
                self.agentsService.activityStore.append(.live(
                    kind: "show_launch_form", summary: "Opened the launch form", origin: .external(clientID: "show_launch_form")))
                return LaunchFormShown(shown: true, tab: ShowLaunchFormTool.tabs.first { $0.value == shows }?.key, image: image,
                                       imageSource: inCatalogue.map { $0 ? "catalogue" : "custom" })
            }
        })
    }
}
