// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct RecentLaunchesView: View {
    @Bindable var store: RecentLaunchStore
    var launchModel: SessionLaunchModel?
    var onRelaunched: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filterText = ""
    @State private var showRelaunchProgress = false

    private var filteredLaunches: [RecentLaunch] {
        guard !filterText.isEmpty else { return store.launches }
        let query = filterText.lowercased()
        return store.launches.filter {
            $0.name.lowercased().contains(query) ||
            $0.type.lowercased().contains(query) ||
            $0.imageLabel.lowercased().contains(query)
        }
    }

    /// Boundary discriminator for the empty↔content cross-fade.
    private var launchesState: DataState {
        filteredLaunches.isEmpty ? .empty : .content
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Recent Launches", systemImage: "clock.arrow.circlepath")
                        .font(.headline)
                    Spacer()
                    if !store.launches.isEmpty {
                        Button("Clear") {
                            // User-initiated removal — animate the collapse.
                            withAppAnimation(AppMotion.stateSwap, reduceMotion: reduceMotion) {
                                store.clear()
                            }
                        }
                        .font(.caption)
                        .buttonStyle(.borderless)
                    }
                }

                if !store.launches.isEmpty {
                    TextField("Filter...", text: $filterText)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                }

                // Cross-fade only the empty↔content BOUNDARY. Narrowing a
                // non-empty list with the filter keeps the state at `.content`,
                // so the rows re-filter instantly with no per-keystroke churn.
                DataStateContainer(state: launchesState) {
                    EmptyView()
                } empty: {
                    HStack {
                        Spacer()
                        Text(store.launches.isEmpty ? "No recent launches" : "No matches")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.vertical, 8)
                } error: {
                    EmptyView()
                } content: {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(filteredLaunches) { launch in
                                recentLaunchCard(launch)
                            }
                        }
                    }
                    .frame(maxHeight: 200)
                }
            }
        }
        .pointableArea("portal.recentLaunches", label: String(localized: "Recent Launches"))
        .uiPresented("Relaunch Progress", .sheet, isPresented: $showRelaunchProgress)
        .sheet(isPresented: $showRelaunchProgress) {
            if let model = launchModel {
                LaunchProgressSheet(model: model) {
                    showRelaunchProgress = false
                    onRelaunched?()
                }
            }
        }
    }

    @ViewBuilder
    private func recentLaunchCard(_ launch: RecentLaunch) -> some View {
        HStack(alignment: .top, spacing: 10) {
            // Type icon
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(typeColor(launch.type).opacity(0.15))
                if let asset = typeImageAsset(launch.type) {
                    Image(asset)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 24, height: 24)
                } else {
                    Image(systemName: typeIcon(launch.type))
                        .font(.caption)
                        .foregroundStyle(typeColor(launch.type))
                }
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(launch.name)
                        .font(.caption)
                        .fontWeight(.medium)
                        .lineLimit(1)

                    Text(verbatim: SessionDisplay.typeName(launch.type))
                        .font(.caption2)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(typeColor(launch.type).opacity(0.15))
                        .foregroundStyle(typeColor(launch.type))
                        .clipShape(Capsule())

                    #if os(macOS)
                    if let attribution = launch.agentAttribution {
                        AgentAttributionBadge(attribution: attribution)
                    }
                    #endif
                }

                Text(launch.imageLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                HStack {
                    Text(verbatim: Self.resources(of: launch))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)

                    Spacer()

                    Text(formatDate(launch.launchedAt))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                HStack {
                    // The card's primary action gets a real button shape;
                    // borderless is reserved for the destructive Remove,
                    // which should read quieter than the CTA.
                    Button("Relaunch") {
                        showRelaunchProgress = true
                        Task {
                            if let model = launchModel {
                                let success = await model.relaunch(launch)
                                if success { onRelaunched?() }
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(launchModel?.isAtSessionLimit ?? true)

                    Spacer()

                    Button("Remove", role: .destructive) {
                        // User-initiated removal — animate the row out.
                        withAppAnimation(AppMotion.stateSwap, reduceMotion: reduceMotion) {
                            store.remove(launch)
                        }
                    }
                    .buttonStyle(.borderless)
                }
                .font(.caption2)
            }
        }
        .padding(10)
        .background(Color.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.platformSeparator, lineWidth: 0.5)
        )
        .pointableItem("\(launch.name), \(launch.imageLabel)")
    }

    // MARK: - Display Helpers (delegated to shared SessionDisplay)

    private func typeColor(_ type: String) -> Color { SessionDisplay.typeColor(type) }
    private func typeImageAsset(_ type: String) -> String? { SessionDisplay.typeImageAsset(type) }
    private func typeIcon(_ type: String) -> String { SessionDisplay.typeIcon(type) }

    private func formatDate(_ date: Date) -> String {
        // Locale-aware; a hardcoded dateFormat ignores region ordering.
        date.formatted(date: .abbreviated, time: .omitted)
    }

    /// What a launch asked for: "CPU: 1 · RAM: 4 GB", with " · GPU: 1" when
    /// it asked for GPUs, as its session's card says them; or "Flexible".
    static func resources(of launch: RecentLaunch) -> String {
        guard launch.resourceType == "fixed" else { return String(localized: "Flexible") }
        guard launch.gpus > 0 else { return String(localized: "CPU: \(launch.cores) · RAM: \(launch.ram) GB") }
        return String(localized: "CPU: \(launch.cores) · RAM: \(launch.ram) GB · GPU: \(launch.gpus)")
    }
}
