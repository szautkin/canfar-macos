// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// The status bar along the bottom of the window: what the app is doing,
/// in one line, and how many things went wrong. A click opens the list —
/// newest first, each with its stage or its reason — which is where a
/// failure from a sheet closed long ago can still be read.
struct ActivityBar: View {
    var registry: TaskRegistry
    @State private var showList = false

    var body: some View {
        let tasks = registry.tasks
        Button { showList.toggle() } label: {
            HStack(spacing: 8) {
                if registry.runningCount > 0 {
                    ProgressView().controlSize(.mini)
                } else if registry.pausedCount > 0 {
                    Image(systemName: "pause.circle").foregroundStyle(.secondary)
                } else {
                    Image(systemName: "checkmark.circle").foregroundStyle(.secondary)
                }
                Text(ActivitySummary.line(tasks))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let failures = ActivitySummary.failures(tasks) {
                    Text(failures).foregroundStyle(.red)
                }
                Spacer()
                Image(systemName: showList ? "chevron.down" : "chevron.up").foregroundStyle(.secondary)
            }
            .font(.caption)
            .padding(.horizontal, 12)
            .frame(height: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(ActivitySummary.line(tasks)))
        .accessibilityHint(Text("Shows what the app is doing and what went wrong"))
        .pointable("activity.bar", opens: "Activity")
        .uiPresented("Activity", .popover, isPresented: $showList)
        .popover(isPresented: $showList, arrowEdge: .top) {
            ActivityList(registry: registry)
        }
    }
}

/// The tasks in full, newest first.
struct ActivityList: View {
    var registry: TaskRegistry
    /// The rows' height, measured: a scroll view has none of its own, so the
    /// popover, sized by it, cut its rows off at the bottom (the person,
    /// 2026-11-28). The rows scroll past `rowsMax`.
    @State private var rowsHeight: CGFloat = 0
    static let rowsMax: CGFloat = 360

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Activity").font(.headline)
                Spacer()
                if registry.tasks.contains(where: \.isFinished) {
                    Button("Clear Finished") { registry.clearFinished() }
                        .controlSize(.small)
                }
            }
            if registry.tasks.isEmpty {
                Text("Nothing has run since Verbinal started.").font(.caption).foregroundStyle(.secondary)
            } else {
                // Redrawn each second while something runs, so its time grows.
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(ActivitySummary.lines(registry.tasks, now: context.date).enumerated()), id: \.offset) { _, line in
                                row(line)
                            }
                        }
                        .background {
                            GeometryReader { Color.clear.preference(key: ActivityRowsHeight.self, value: $0.size.height) }
                        }
                    }
                    .frame(height: min(rowsHeight, Self.rowsMax))
                    .onPreferenceChange(ActivityRowsHeight.self) { rowsHeight = $0 }
                }
            }
        }
        .padding(12)
        .frame(width: 420)
        .frame(maxHeight: 420)
    }

    private func row(_ line: ActivitySummary.Line) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: Self.icon(line.progress))
                .foregroundStyle(Self.color(line.progress))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline) {
                    Text(line.title).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text(line.startedBy).font(.caption2).foregroundStyle(.secondary)
                }
                if let fraction = line.fraction, !line.progress.isOver {
                    ProgressView(value: fraction)
                        .controlSize(.small)
                        .accessibilityLabel(Text(line.title))
                }
                // A failure's reason can be a paragraph — the one thing the
                // list was opened for, so it is never cut.
                Text(line.detail)
                    .font(.caption)
                    .foregroundStyle(line.progress.isOver ? Self.color(line.progress) : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    // Selectable text keeps its first words for assistive
                    // reading; a new identity when they change keeps what
                    // list_ui_targets reads the same as what is shown.
                    .id(line.detail)
            }
            if line.canPause {
                // The person pauses and resumes it here; an assistant, with
                // pause_activity and resume_activity (plan 40).
                if line.progress == .paused {
                    Button("Resume") { _ = registry.resume(line.id, by: .person) }
                        .controlSize(.small)
                        .help("Go on from where it stopped")
                } else {
                    Button("Pause") { _ = registry.pause(line.id, by: .person) }
                        .controlSize(.small)
                        .help("Stop it where it is, until you resume it")
                }
            }
            if line.canRetry {
                // The person tries it again here; an assistant, a sync, with
                // retry_activity (plan 44 E).
                Button("Retry") { _ = registry.retry(line.id, by: .person) }
                    .controlSize(.small)
                    .help("Try it again now")
            }
        }
    }

    private static func icon(_ progress: TaskProgress) -> String {
        switch progress {
        case .running: return "stopwatch"
        case .paused: return "pause.circle"
        case .succeeded: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.octagon.fill"
        case .cancelled: return "xmark.circle"
        case .refused: return "hand.raised.circle"
        }
    }

    private static func color(_ progress: TaskProgress) -> Color {
        switch progress {
        case .running, .paused: return .secondary
        case .succeeded: return .green
        case .failed: return .red
        case .cancelled: return .orange
        case .refused: return .secondary
        }
    }
}

/// The activity list's rows, as tall as they are laid out.
private struct ActivityRowsHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private extension TaskProgress {
    /// It ended, one way or another.
    var isOver: Bool { self != .running && self != .paused }
}
