// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct HeadlessJobsDetailSheet: View {
    @Bindable var model: HeadlessMonitorModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedTab = JobTab.running
    @State private var listing = JobListing()
    /// Words to narrow the list by: a job's name, image or id.
    @State private var filter = ""
    /// How many of the matching jobs the list holds — a page at a time, so it
    /// never holds ten thousand; the filter finds any of them.
    @State private var shownUpTo = Self.pageSize
    static let pageSize = 500
    @State private var events: EventsAndLogs?
    @State private var eventsFetch: Task<Void, Never>?

    /// The job whose info popover is showing: one at a time.
    @State private var infoPopoverJobID: String?

    /// Job awaiting the running-only delete confirmation dialog.
    /// Terminated jobs bypass this — they delete on click since
    /// they're metadata-only removal (no live container to stop).
    @State private var deleteConfirmJob: HeadlessJob?

    enum JobTab: String {
        case running, pending, completed, failed, history
    }

    // Labels routed through the catalog — tuple Strings interpolated
    // into Text are NOT auto-localized like Text literals are.
    private var tabs: [(id: JobTab, label: String, count: Int, color: Color)] {
        [
            (.running, String(localized: "Running"), model.runningCount, .green),
            (.pending, String(localized: "Pending"), model.pendingCount, .orange),
            (.completed, String(localized: "Completed"), model.completedCount, .blue),
            (.failed, String(localized: "Failed"), model.failedCount, .red),
        ] + (model.history.map { [(.history, String(localized: "History"), $0.jobs.count, .gray)] } ?? [])
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Batch Jobs")
                    .font(.headline)
                Text("(\(String(model.jobs.count)) total)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                // 2026-05-21 add: manual refresh next to Close.
                // The polling cadence (45s) is slow when the user
                // just touched a job and wants to confirm Skaha's
                // state. Spinner replaces the icon during in-flight
                // refresh; ⌘R keyboard shortcut for power users.
                Button {
                    Task { await model.loadJobs() }
                } label: {
                    if model.load.isWorking {
                        HStack(spacing: 4) {
                            ProgressView().controlSize(.small)
                            Text("Refreshing…")
                        }
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(model.load.isWorking)
                .help("Refresh batch jobs from Skaha now")
                Button("Close") { dismiss() }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.cancelAction)
                    .help("Close this dialog (⎋)")
            }
            .padding(20)

            // Tab bar
            HStack(spacing: 4) {
                ForEach(tabs, id: \.id) { tab in
                    Button {
                        selectedTab = tab.id
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(tab.color)
                                .frame(width: 6, height: 6)
                            Text("\(tab.label) (\(String(tab.count)))")
                                .font(.caption)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(selectedTab == tab.id ? tab.color.opacity(0.15) : Color.clear)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .pointableTab(selected: selectedTab == tab.id)
                }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)

            Divider()

            // The filter, on every tab, always (the person, plan 30 B).
            filterField
            // Job list: the tab's jobs the filter leaves, newest first, a page at a time.
            let listed = listing.of(model.jobs, tab: selectedTab, filter: filter)
            if selectedTab == .history, let history = model.history {
                JobHistoryList(history: history, filter: filter)
            } else if listed.inTab == 0 {
                Spacer()
                Text(emptyStateText)
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                let matching = listed.matching
                if matching.isEmpty {
                    Spacer()
                    Text("No jobs match")
                        .foregroundStyle(.secondary)
                    Spacer()
                } else {
                    List(matching.prefix(shownUpTo)) { job in
                        jobRow(job)
                    }
                    .listStyle(.inset)
                    if matching.count > shownUpTo {
                        moreBar(shown: shownUpTo, of: matching.count)
                    }
                }
            }
        }
        .onChange(of: filter) { _, _ in shownUpTo = Self.pageSize }
        .onChange(of: selectedTab) { _, _ in shownUpTo = Self.pageSize }
        .sheetFrame(minWidth: 600, minHeight: 400)
        .onAppear { selectedTab = JobTab(rawValue: Self.firstTab(tabs.map { ($0.id.rawValue, $0.count) })) ?? .running }
        .onDisappear { eventsFetch?.cancel() }
        // Registered once here, not on each of the rows.
        .uiPresented("Job Details", .popover, item: $infoPopoverJobID)
        .uiPresented("Job Events and Logs", .sheet, item: $events)
        .sheet(item: $events) { shown in
            SessionEventsSheet(title: shown.title, events: shown.events, logs: shown.logs)
        }
        // Single confirmation dialog at sheet level — only
        // running / pending jobs trip this (terminated ones
        // delete on click since they're metadata-only).
        // `confirmationDialog` is the macOS-native pattern for
        // destructive-with-explanation per the 2026-05-19 UX
        // consult; Alert would also work but
        // confirmationDialog reads as more action-focused.
        .uiPresented("Stop and Delete the Job?", .confirmation, item: $deleteConfirmJob)
        .confirmationDialog(
            "Stop and delete this running job?",
            isPresented: Binding(
                get: { deleteConfirmJob != nil },
                set: { if !$0 { deleteConfirmJob = nil } }
            ),
            titleVisibility: .visible,
            presenting: deleteConfirmJob
        ) { job in
            Button("Stop and Delete", role: .destructive) {
                let id = job.id
                deleteConfirmJob = nil
                Task { await model.deleteJob(id: id) }
            }
            Button("Cancel", role: .cancel) {
                deleteConfirmJob = nil
            }
        } message: { job in
            Text("The container for \"\(job.name)\" will be killed immediately and any unsaved work inside it will be lost.")
        }
    }

    // MARK: - Job Row

    private func jobRow(_ job: HeadlessJob) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(job.name)
                    .fontWeight(.medium)
                Text(job.imageLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if !job.cpuAllocated.isEmpty {
                Text("\(job.cpuAllocated)c")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            if !job.memoryAllocated.isEmpty {
                // Route through the popover's formatter so the
                // row reads "1Gi" instead of Skaha's noisy
                // "1.07Gi" round-trip (1 GiB binary ≈ 1.073 GB
                // decimal). Single source of truth between the
                // row and the popover's Resources section.
                Text(HeadlessJobInfoPopover.formatMemory(job.memoryAllocated))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            if !job.startedTime.isEmpty {
                Text(formatTime(job.startedTime))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Text(verbatim: SessionDisplay.localizedStatus(job.status))
                .font(.caption2)
                .fontWeight(.semibold)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(statusColor(for: job).opacity(0.15))
                .foregroundStyle(statusColor(for: job))
                .clipShape(Capsule())

            // Trailing icon strip: info + delete. Always visible
            // (not hover-revealed) per the 2026-05-19 UX consult —
            // hover-reveal is invisible to first-time users at
            // this row density (40pt) and has no keyboard path.
            // Mirrors Finder's Tags column / Notes' attachment-row
            // affordances.
            infoIconButton(for: job)
            deleteIconButton(for: job)
        }
        .contextMenu {
            // Keep the context menu too — power users who already
            // learned the right-click flow shouldn't lose it.
            // The icons just make the actions discoverable for
            // everyone else.
            Button("View Events & Logs") {
                showEvents(for: job)
            }
            Divider()
            Button(job.isTerminal ? "Delete" : "Stop and Delete",
                   role: .destructive) {
                requestDelete(job)
            }
            .disabled(model.deletingJobIDs.contains(job.id))
        }
        // On the row, so that it is anchored to the job it describes.
        .popover(
            isPresented: infoPopover(job),
            arrowEdge: .trailing
        ) {
            HeadlessJobInfoPopover(job: job)
        }
        // The row's buttons stay elements of their own, for VoiceOver and for
        // assistants; the actions offer the same from the row.
        .accessibilityElement(children: .contain)
        .accessibilityActions {
            Button("Show details") { infoPopoverJobID = job.id }
            if !model.deletingJobIDs.contains(job.id) {
                Button(job.isTerminal ? "Delete job" : "Stop and delete job") {
                    requestDelete(job)
                }
            }
        }
    }

    /// Whether `job`'s details popover is the one showing.
    private func infoPopover(_ job: HeadlessJob) -> Binding<Bool> {
        Binding(get: { infoPopoverJobID == job.id },
                set: { if !$0 { infoPopoverJobID = nil } })
    }

    // MARK: - Icon buttons

    private func infoIconButton(for job: HeadlessJob) -> some View {
        Button {
            infoPopoverJobID = job.id
        } label: {
            Image(systemName: "info.circle")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .help("Show job details")
        .accessibilityLabel("Job details")
        .accessibilityHint("Opens a popover with the job's id, image, resources, and timing.")
        .opens("Job Details")
    }

    @ViewBuilder
    private func deleteIconButton(for job: HeadlessJob) -> some View {
        if model.deletingJobIDs.contains(job.id) {
            // In-flight: pulsing hourglass while the round-trip
            // completes. Replaces the trash entirely so the user
            // can't double-click during the in-flight window. The
            // repeating pulse is suppressed entirely under Reduce
            // Motion — a static glyph still conveys the in-flight
            // state without an endless animation.
            Image(systemName: "hourglass")
                .font(.callout)
                .foregroundStyle(.tertiary)
                .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
                .accessibilityLabel("Delete in progress")
        } else {
            Button(role: .destructive) {
                requestDelete(job)
            } label: {
                Image(systemName: "trash")
                    .font(.callout)
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .foregroundStyle(.secondary)
            .help(job.isTerminal ? "Delete job" : "Stop and delete this running job")
            .accessibilityLabel(job.isTerminal ? "Delete job" : "Stop and delete job")
            .accessibilityHint(job.isTerminal
                               ? "Removes the job from the list. Cannot be undone."
                               : "Stops the running container immediately. Requires confirmation.")
        }
    }


    /// An ended job goes at once, being only its record; a live one is asked about.
    private func requestDelete(_ job: HeadlessJob) {
        guard !model.deletingJobIDs.contains(job.id) else { return }
        if job.isTerminal {
            Task { await model.deleteJob(id: job.id) }
        } else {
            deleteConfirmJob = job
        }
    }

    // MARK: - Filter and pages

    /// The jobs the filter leaves — every word in a job's name, image or id —
    /// newest first.
    static func matching(_ jobs: [HeadlessJob], filter: String) -> [HeadlessJob] {
        SearchableChoice.matches(jobs, query: filter) { "\($0.name) \($0.image) \($0.id)" }
            // To the second: with and without a fraction, the strings do not compare.
            .sorted { ($0.startedTime.prefix(19), $0.id) > ($1.startedTime.prefix(19), $1.id) }
    }

    private var filterField: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Filter jobs by name, image or id", text: $filter)
                .textFieldStyle(.roundedBorder)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    private func moreBar(shown: Int, of total: Int) -> some View {
        HStack {
            Text("Showing \(shown) of \(total)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Show \(min(Self.pageSize, total - shown)) More") { shownUpTo += Self.pageSize }
                .controlSize(.small)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    // MARK: - Helpers

    /// The tab it opens on: the first with anything in it — History when
    /// nothing is listed now — else Running.
    static func firstTab(_ counts: [(id: String, count: Int)]) -> String {
        counts.first { $0.count > 0 }?.id ?? "running"
    }

    /// Whole sentences per tab (not "No \(tab) jobs") so French gets
    /// correct grammar: « Aucune tâche en cours », not a raw English
    /// tab id interpolated into a template.
    private var emptyStateText: String {
        switch selectedTab {
        case .running:   return String(localized: "No running jobs")
        case .pending:   return String(localized: "No pending jobs")
        case .completed: return String(localized: "No completed jobs")
        // History is listed by JobHistoryList, which words its own.
        case .failed, .history: return String(localized: "No failed jobs")
        }
    }

    private func statusColor(for job: HeadlessJob) -> Color {
        if job.isRunning { return .green }
        if job.isPending { return .orange }
        if job.isCompleted { return .blue }
        return job.isFailed ? .red : .gray
    }

    /// Parsed by the shared formatters: a list of ten thousand scrolls
    /// without making two formatters for every row it shows.
    private func formatTime(_ isoString: String) -> String {
        SharedFormatters.isoDate(isoString)?.formatted(date: .abbreviated, time: .shortened) ?? isoString
    }

    private func showEvents(for job: HeadlessJob) {
        eventsFetch?.cancel()
        eventsFetch = Task {
            async let e = model.getEvents(id: job.id)
            async let l = model.getLogs(id: job.id)
            let fetched = EventsAndLogs(title: job.name, events: await e, logs: await l)
            // Another job's were asked for meanwhile.
            guard !Task.isCancelled else { return }
            events = fetched
        }
    }
}

/// The tab's jobs the filter leaves, remembered: ten thousand are not filtered
/// and sorted again each time something else on the sheet changes.
@MainActor
final class JobListing {
    private var asked: (jobs: [HeadlessJob], tab: HeadlessJobsDetailSheet.JobTab, filter: String)?
    private var answer: (inTab: Int, matching: [HeadlessJob]) = (0, [])

    func of(_ jobs: [HeadlessJob], tab: HeadlessJobsDetailSheet.JobTab,
            filter: String) -> (inTab: Int, matching: [HeadlessJob]) {
        if let asked, asked.tab == tab, asked.filter == filter, asked.jobs == jobs { return answer }
        let inTab = jobs.filter { job in
            switch tab {
            case .running: job.isRunning
            case .pending: job.isPending
            case .completed: job.isCompleted
            case .failed: job.isFailed
            case .history: true
            }
        }
        answer = (inTab.count, HeadlessJobsDetailSheet.matching(inTab, filter: filter))
        asked = (jobs, tab, filter)
        return answer
    }
}

/// The jobs CANFAR no longer lists — the only place a failure from an hour
/// ago still has its reason.
struct JobHistoryList: View {
    var history: JobHistoryStore
    /// The sheet's filter: words of a job's name, image, id or why it failed.
    var filter = ""
    @State private var confirmingClear = false

    /// The kept jobs the filter leaves, in the history's order.
    static func matching(_ jobs: [JobRecord], filter: String) -> [JobRecord] {
        SearchableChoice.matches(jobs, query: filter) { "\($0.name) \($0.image) \($0.id) \($0.failureReason ?? "")" }
    }

    var body: some View {
        let shown = Self.matching(history.jobs, filter: filter)
        if history.jobs.isEmpty {
            Spacer()
            Text("Nothing has finished yet. Jobs appear here as they end, and stay after CANFAR removes them.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Spacer()
        } else {
            HStack {
                Text("Kept on this Mac after CANFAR removes the job.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Clear History", role: .destructive) { confirmingClear = true }
                    .controlSize(.small)
                    .uiPresented("Clear the Job History?", .confirmation, isPresented: $confirmingClear)
                    .confirmationDialog("Clear the job history?", isPresented: $confirmingClear,
                                        titleVisibility: .visible) {
                        Button("Clear History", role: .destructive) { history.clear() }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Why each job failed is kept only here. This cannot be undone.")
                    }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            if shown.isEmpty {
                Spacer()
                Text("No jobs match")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                List(shown) { job in
                    let failed = job.outcome == .failed
                    // The reason when there is one; otherwise what it was.
                    let detail = failed && job.failureReason?.isEmpty == false
                        ? "\(job.summary) — \(job.failureReason ?? "")" : job.summary
                    let finished = SharedFormatters.userMediumDateShortTime.string(from: job.finishedAt)
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: failed ? "xmark.octagon.fill" : "checkmark.circle.fill")
                            .foregroundStyle(failed ? .red : .green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: job.name).fontWeight(.medium)
                            Text(verbatim: detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Text(verbatim: finished)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    // Read as one entry, its name first — "qa-run, Failed" — then
                    // what it was and when it ended.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: job.name + ", ") + Text(failed ? "Failed" : "Succeeded"))
                    .accessibilityValue(Text(verbatim: "\(detail), \(finished)"))
                }
                .listStyle(.inset)
            }
        }
    }
}
