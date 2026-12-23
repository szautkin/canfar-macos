// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import Foundation
import VerbinalKit
import MCPCore

/// Composes the canfar-mac MCP tool surface from `AppState`'s services.
///
/// Each tool here is constructed with the *minimal* set of capabilities
/// it needs — never the whole `AppState`. That keeps tool tests trivial:
/// inject stubs for the closures and call `invoke` directly.
///
/// This file is the composition root plus the app-wide reads (current view,
/// auth, navigation, endpoints); the parts it puts together are in
/// `AppState+AgentTools+Domains.swift`. Each module's factories live in its
/// own `AppState+<Module>Tools.swift`.
extension AppState {
    /// Every tool an assistant gets, made anew. What applies their proposals
    /// is registered apart, once, as the app starts (`registerWriteAppliers`).
    func makeAgentTools() -> [any AITool] {
        // In the order assistants are given them.
        let parts: [[any AITool]] = [
            makeAppWideTools(),
            makeArchiveReadTools(),
            makeResearchReadTools(),
            makeStorageReadTools(),
            makeSessionAndJobTools(),
            makeImageTools(),
            makeFITSFileTools(),
            makeKeptWorkWriteTools(),
            makeStorageWriteTools(),
            makeSessionWriteTools(),
            makeComputeAndSyncTools(),
            makeAccountTools(),
            makeGuideTools(),
            makeSearchControlTools(),
            makeViewerTools(),
            makeShellAndProposalTools(),
        ]
        return parts.flatMap { $0 }
    }

    // MARK: - Foundational

    func makeGetCurrentViewTool() -> GetCurrentViewTool {
        // Body extracted to an instance @MainActor method below.
        // Closure captures `self` weakly; if `self` is gone the
        // snapshot falls back to a "no app" default. Reads better
        // than nesting two `[weak self]` MainActor.run blocks and
        // closes the strict-concurrency warning about `self` being
        // captured twice across actor hops.
        return GetCurrentViewTool(snapshot: { [weak self] in
            await self?.snapshotCurrentView() ?? Self.unknownCurrentViewOutput
        })
    }

    @MainActor
    func snapshotCurrentView() -> GetCurrentViewTool.Output {
        let hasResults = !searchModel.resultsModel.results.isEmpty
        var view = GetCurrentViewTool.Output(
            mode: currentMode.key,
            modeTitle: currentMode.title,
            isAuthenticated: isAuthenticated,
            username: username,
            searchFocusRA: pendingSearchCoordinate?.ra,
            searchFocusDec: pendingSearchCoordinate?.dec,
            searchTab: searchModel.selectedTab.rawValue,
            searchResultsTotal: hasResults ? searchModel.resultsModel.totalRows : nil,
            searchResultsFiltered: hasResults ? searchModel.resultsModel.filteredCount : nil,
            // Real open tabs from the app-owned host (plus a pending open
            // that hasn't been consumed by the viewer yet).
            openFITSPaths: fitsTabHost.tabs.filter(\.isLoaded).compactMap { $0.fileURL?.path }
                + (pendingFITSURL.map { [$0.path] } ?? []),
            pendingViewerChoice: pendingViewerChoiceURL.map { url in
                GetCurrentViewTool.Output.PendingViewerChoice(
                    path: LocalFolderAccessStore.userFacingPath(for: url),
                    filename: url.lastPathComponent,
                    note: Self.viewerChoiceAgentNote(filename: url.lastPathComponent))
            },
            pendingProposalsCount: agentsService.pendingProposals.count,
            agentsEnabled: agentsService.isEnabled,
            autoApplyEnabled: agentsService.autoApplyWrites,
            followAgentActivityEnabled: agentsService.followAgentActivity
        )
        view.standingRules = aiGuideService.snapshot().standingRules
        view.permissions = ChangeCatalog.table(agentsService.permissions)
        view.presented = UIPresentations.shared.shown.map(\.name)
        view.screen = screenName
        view.hints = Dictionary(grouping: uiHints.hints, by: \.set)
            .map { GetCurrentViewTool.Output.HintSet(set: $0.key, hints: $0.value.map(\.id)) }
            .sorted { $0.set < $1.set }
        let results = searchModel.resultsModel
        if let rowID = results.openDetailRowID, let row = results.result(forID: rowID) {
            view.openSearchDetail = .init(id: rowID,
                                          publisherID: results.columns.publisherID(in: row),
                                          observationID: results.columns.value(in: row, forID: "obsid"))
        }
        if let record = researchModel.selectedObservation {
            view.selectedResearchRecord = .init(id: record.id.uuidString, publisherID: record.publisherID,
                                                observationID: record.observationID)
        }
        return view
    }

    // Immutable defaults; `nonisolated` so the snapshot closure
    // can read them without an actor hop on the "self is gone"
    // fallback path.
    nonisolated fileprivate static let unknownCurrentViewOutput = GetCurrentViewTool.Output(
        mode: "unknown", modeTitle: "Unknown",
        isAuthenticated: false, username: "",
        searchFocusRA: nil, searchFocusDec: nil,
        searchTab: nil,
        searchResultsTotal: nil,
        searchResultsFiltered: nil,
        openFITSPaths: [],
        pendingViewerChoice: nil,
        pendingProposalsCount: 0,
        agentsEnabled: false,
        autoApplyEnabled: false,
        followAgentActivityEnabled: false
    )


    func makeGetAuthStateTool() -> GetAuthStateTool {
        // Same extract-to-method pattern as `makeGetCurrentViewTool`.
        return GetAuthStateTool(snapshot: { [weak self] in
            await self?.snapshotAuthState() ?? Self.unknownAuthStateOutput
        })
    }

    @MainActor
    fileprivate func snapshotAuthState() -> GetAuthStateTool.Output {
        let info = userInfo
        let display: String? = {
            guard let info else { return nil }
            let parts = [info.firstName, info.lastName].compactMap { $0 }
            let combined = parts.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            return combined.isEmpty ? nil : combined
        }()
        return GetAuthStateTool.Output(
            isAuthenticated: isAuthenticated,
            username: username,
            displayName: display
        )
    }

    nonisolated fileprivate static let unknownAuthStateOutput = GetAuthStateTool.Output(
        isAuthenticated: false,
        username: "",
        displayName: nil
    )


    func makeNavigateToTool() -> NavigateToTool {
        let activity = agentsService.activityStore
        return NavigateToTool(navigate: { [weak self] mode in
            guard let self else { return nil }
            return await MainActor.run {
                self.navigateTo(mode)
                activity.append(.live(
                    kind: "navigate_to",
                    summary: "Navigated to \(mode.title)",
                    origin: .external(clientID: "navigate_to")
                ))
                return AXElementSource.anyShowing ? nil : UISnapshot.notShowing
            }
        })
    }

    /// The endpoints as they are when asked — live, not as they were when the
    /// tool was made — and the catalogue mirrors in their order (plan 58).
    func makeGetEndpointsTool() -> GetEndpointsTool {
        GetEndpointsTool(snapshot: { [liveEndpoints, mirrors = catalogueMirrors.live] in
            let endpoints = liveEndpoints.current
            return .init(loginBaseURL: endpoints.loginBaseURL,
                         skahaBaseURL: endpoints.skahaBaseURL,
                         acBaseURL: endpoints.acBaseURL,
                         storageBaseURL: endpoints.storageBaseURL,
                         registryBaseURL: endpoints.registryBaseURL,
                         archiveBaseURL: endpoints.archiveBaseURL,
                         externalBaseURL: endpoints.externalBaseURL,
                         catalogueMirrors: mirrors.current.map(GetEndpointsTool.Output.Mirror.init))
        })
    }
}
