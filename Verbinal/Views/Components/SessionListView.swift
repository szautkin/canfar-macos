// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct SessionListView: View {
    @Bindable var model: SessionListModel
    /// Opens the launch form; no button without it.
    var onLaunch: (() -> Void)? = nil
    @Environment(\.openURL) private var openURL
    @State private var sessionToDelete: Session?
    @State private var showDeleteConfirmation = false
    @State private var events: EventsAndLogs?
    @State private var eventsFetch: Task<Void, Never>?

    // Action feedback
    @State private var showActionSheet = false
    @State private var actionStep = ActionProgressSheet.Step.waiting
    /// Which action the sheet reports: an earlier one, dismissed, says nothing.
    @State private var actionCount = 0

    /// Boundary discriminator for the empty↔content cross-fade. The header
    /// spinner covers the loading affordance, so there is no `.loading`
    /// branch here; the error `Label` renders separately below.
    private var sessionsState: DataState {
        (model.sessions.isEmpty && !model.load.isWorking) ? .empty : .content
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                // Header
                HStack {
                    Label(
                        "Active Sessions (\(model.sessions.count))",
                        systemImage: "rectangle.stack"
                    )
                    .font(.headline)

                    if model.isPolling {
                        HStack(spacing: 4) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Auto-refresh \(model.pollCountdown)s")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    if model.load.isWorking {
                        ProgressView()
                            .controlSize(.small)
                    }

                    Button {
                        Task { await model.loadSessions() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help("Refresh active sessions")
                    .accessibilityLabel("Refresh sessions")

                    if let onLaunch {
                        Button(action: onLaunch) {
                            Label("Launch Session", systemImage: "plus.circle")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .pointable("portal.openLaunchForm", opens: "Launch Session")
                    }
                }

                // Cross-fade the empty↔content BOUNDARY only. The 15 s
                // auto-poll keeps the state at `.content` and swaps cards in
                // place with no animation — never a flickering carousel.
                DataStateContainer(state: sessionsState) {
                    EmptyView()
                } empty: {
                    HStack {
                        Spacer()
                        VStack(spacing: 8) {
                            Image(systemName: "tray")
                                .font(.title)
                                .foregroundStyle(.tertiary)
                            Text("No active sessions")
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 20)
                        Spacer()
                    }
                } error: {
                    EmptyView()
                } content: {
                    // Three to a row, each a third: more wrap rather than squeeze.
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3),
                              spacing: 12) {
                        ForEach(model.sessions) { session in
                            sessionCard(session)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }

                if model.load.problem != nil {
                    ProblemView(problem: model.load.problem, retry: { Task { await model.loadSessions() } }, compact: true)
                }
            }
        }
        .pointableArea("portal.sessions", label: String(localized: "Active Sessions"))
        .uiPresented("Delete the Session?", .confirmation, isPresented: $showDeleteConfirmation)
        .confirmationDialog(
            "Delete Session",
            isPresented: $showDeleteConfirmation,
            presenting: sessionToDelete
        ) { session in
            Button("Delete", role: .destructive) {
                performAction(
                    title: String(localized: "Deleting Session"),
                    successMessage: String(localized: "Session '\(session.sessionName)' deleted.")
                ) {
                    await model.deleteSession(id: session.id)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { session in
            Text("Are you sure you want to delete '\(session.sessionName)'? This action cannot be undone.")
        }
        .uiPresented("Session Action", .sheet, isPresented: $showActionSheet)
        .sheet(isPresented: $showActionSheet) {
            ActionProgressSheet(step: actionStep) { showActionSheet = false }
        }
        .uiPresented("Session Events", .sheet, item: $events)
        .sheet(item: $events) { shown in
            SessionEventsSheet(title: shown.title, events: shown.events, logs: shown.logs)
        }
        .onDisappear { eventsFetch?.cancel() }
    }

    /// `action` answers why it failed, or nil.
    private func performAction(title: String, successMessage: String, action: @escaping () async -> String?) {
        actionCount += 1
        let mine = actionCount
        actionStep = .working("\(title)…")
        showActionSheet = true
        Task {
            let failure = await action()
            guard mine == actionCount else { return }
            actionStep = failure.map { .failed(String(localized: "Action Failed"), $0) }
                ?? .succeeded(title, successMessage)
        }
    }

    private func showEvents(of session: Session) {
        eventsFetch?.cancel()
        eventsFetch = Task {
            async let e = model.getSessionEvents(id: session.id)
            async let l = model.getSessionLogs(id: session.id)
            let fetched = EventsAndLogs(title: session.sessionName, events: await e, logs: await l)
            // Another session's were asked for meanwhile.
            guard !Task.isCancelled else { return }
            events = fetched
        }
    }

    @ViewBuilder
    private func sessionCard(_ session: Session) -> some View {
        SessionCardView(
            session: session,
            onOpen: {
                if let url = model.connectURL(for: session) { openURL(url) }
            },
            onDelete: {
                sessionToDelete = session
                showDeleteConfirmation = true
            },
            onRenew: {
                performAction(
                    title: String(localized: "Renewing Session"),
                    successMessage: String(localized: "Session '\(session.sessionName)' renewed.")
                ) {
                    await model.renewSession(id: session.id)
                }
            },
            onEvents: { showEvents(of: session) }
        )
    }
}
