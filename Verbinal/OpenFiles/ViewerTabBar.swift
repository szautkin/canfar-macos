// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import VerbinalKit

/// A viewer's tabs, whichever viewer it is (plan 99). The tab in front is
/// always in sight; when they do not all fit, a menu lists every one.
struct ViewerTabBar<Host: ViewerTabHosting & Observable>: View {
    let host: Host

    /// A longer name is cut in the middle: its end tells one product from another.
    private static var longestName: CGFloat { 220 }

    var body: some View {
        let names = host.tabNames
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                row(names)
                newTab
                Spacer(minLength: 0)
            }
            HStack(spacing: 0) {
                scrolling(names)
                newTab
                everyTab(names)
            }
        }
        .padding(.horizontal, 4)
        .frame(height: 30)
        .background(.bar)
    }

    private func row(_ names: [String]) -> some View {
        HStack(spacing: 2) {
            ForEach(Array(zip(host.tabs, names)), id: \.0.id) { tab, name in
                ViewerTabButton(tab: tab, name: name, isInFront: tab === host.documents.front,
                                longestName: Self.longestName, isAlone: host.tabs.count == 1,
                                show: { host.show(tab) }, close: { host.closeTab(tab) },
                                closeOthers: { host.documents.closeOthers(than: tab.id) })
            }
        }
    }

    private func scrolling(_ names: [String]) -> some View {
        ScrollViewReader { scroller in
            ScrollView(.horizontal, showsIndicators: false) { row(names) }
                .onAppear { reveal(by: scroller) }
                .onChange(of: InSight(front: host.documents.front?.id, names: names)) { _, _ in
                    withAnimation(.easeOut(duration: 0.15)) { reveal(by: scroller) }
                }
                // Narrower, the bar must not leave it behind the edge.
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in reveal(by: scroller) }
        }
    }

    /// Scrolls as little as shows the whole tab in front.
    private func reveal(by scroller: ScrollViewProxy) {
        if let front = host.documents.front { scroller.scrollTo(front.id) }
    }

    /// What moves the tabs along the bar: another in front, one opened or
    /// closed, a name grown.
    private struct InSight: Equatable {
        let front: Host.Document.ID?
        let names: [String]
    }

    private var newTab: some View {
        Button { host.newTab() } label: {
            Image(systemName: "plus")
                .font(.caption)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("New tab"))
        .help(Text("New tab (⌘T)"))
    }

    private func everyTab(_ names: [String]) -> some View {
        Menu {
            ForEach(Array(zip(host.tabs, names)), id: \.0.id) { tab, name in
                Toggle(isOn: Binding(get: { tab === host.documents.front }, set: { _ in host.show(tab) })) {
                    Text(verbatim: name)
                }
            }
        } label: {
            Text(verbatim: "\(host.tabs.count)").font(.caption.monospacedDigit())
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel(Text("All open files"))
        .help(Text("All open files"))
    }
}

/// One tab: its name, its ×, and what a right click offers.
private struct ViewerTabButton<Document: ViewerDocument>: View {
    let tab: Document
    let name: String
    let isInFront: Bool
    let longestName: CGFloat
    let isAlone: Bool
    let show: () -> Void
    let close: () -> Void
    let closeOthers: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button(action: show) {
                HStack(spacing: 5) {
                    sign
                    Text(verbatim: name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: longestName)
                }
                .padding(.leading, 8)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(isInFront ? .primary : .secondary)
            .accessibilityLabel(Text(verbatim: name))
            .accessibilityValue(state)
            .accessibilityHint(Text("Switch to this tab"))
            .pointableTab(selected: isInFront)

            // Every tab, the last too: closed, the viewer is empty, with its
            // recent files (QA 83, 83-H-7).
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.caption2)
                    .padding(4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel(Text("Close tab"))
            .accessibilityHint(Text("Close \(name)"))
        }
        .font(.caption)
        .padding(.trailing, 2)
        .background(isInFront ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .overlay(alignment: .bottom) {
            if isInFront { Capsule().fill(Color.accentColor).frame(height: 2).padding(.horizontal, 6) }
        }
        .help(Text(verbatim: tab.fileURL.map(FileOrigins.shared.place(of:)) ?? name))
        .contextMenu {
            Button("Close Tab", action: close)
            Button("Close Other Tabs", action: closeOthers).disabled(isAlone)
            if let file = tab.fileURL {
                Divider()
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            }
        }
    }

    /// Loading, or failed: seen without going to the tab.
    @ViewBuilder
    private var sign: some View {
        if tab.document.state.isOpening {
            ProgressView().controlSize(.mini).frame(width: 12, height: 12)
        } else if tab.document.state.problem != nil {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }

    private var state: Text {
        if tab.document.state.isOpening { return Text("Opening…") }
        return tab.document.state.problem.map { Text(verbatim: $0.message) } ?? Text(verbatim: "")
    }
}
