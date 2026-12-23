// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// The channels under the thumb (plan 47 5.2): the cube's mean spectrum drawn
/// behind a wide scrubber, a tick for each channel crossed and a firmer one on
/// a peak, and where the channel is on the spectral axis.
struct iOSChannelScrubber: View {
    var model: CubeViewerModel

    @State private var dragging = false

    private var lastChannel: Int { max(model.nz - 1, 0) }

    /// A channel whose mean is higher than both neighbours'.
    private func isPeak(_ channel: Int) -> Bool {
        guard let profile = model.channelProfile, channel > 0, channel < profile.count - 1 else { return false }
        return profile[channel].isFinite && profile[channel] > profile[channel - 1] && profile[channel] > profile[channel + 1]
    }

    /// iPhone on its side: one row, so the cube keeps the height (2026-11-29).
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        if verticalSizeClass == .compact {
            HStack(spacing: 10) {
                playButton
                readout.fixedSize()
                strip(height: 34)
                channelCount
            }
        } else {
            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    playButton
                    readout
                    Spacer()
                    channelCount
                }
                strip(height: 44)
            }
        }
    }

    private var playButton: some View {
        Button {
            model.togglePlayback()
        } label: {
            Label(model.isPlaying ? "Pause" : "Play", systemImage: model.isPlaying ? "pause.fill" : "play.fill")
                .labelStyle(.iconOnly)
                .frame(width: 32, height: 28)
        }
        .buttonStyle(.bordered)
    }

    /// Where the channel is on the spectral axis.
    private var readout: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: model.spectralReadout?.primary ?? String(localized: "Channel \(model.channel)"))
                .font(.subheadline.weight(.semibold).monospacedDigit())
            if let secondary = model.spectralReadout?.secondary {
                Text(verbatim: secondary).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }

    private var channelCount: some View {
        Text(verbatim: "\(model.channel) / \(lastChannel)")
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
    }

    /// The mean spectrum under the thumb: drag along it to step through the channels.
    private func strip(height stripHeight: CGFloat) -> some View {
        GeometryReader { geometry in
            let width = geometry.size.width, height = geometry.size.height
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.12))
                if let profile = model.channelProfile {
                    iOSScrubberWaveform(profile: profile).equatable()
                }
                Rectangle()
                    .fill(Color.accentColor)
                    .frame(width: 3, height: height)
                    .offset(x: x(of: model.channel, width) - 1.5)
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: dragging ? 26 : 20, height: dragging ? 26 : 20)
                    .offset(x: x(of: model.channel, width) - (dragging ? 13 : 10))
                    .shadow(radius: 2)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        dragging = true
                        let fraction = min(max(value.location.x / max(width, 1), 0), 1)
                        model.setChannel(Int((fraction * CGFloat(lastChannel)).rounded()))
                    }
                    .onEnded { _ in dragging = false }
            )
        }
        .frame(height: stripHeight)
        // Not while playing, which would tap on every frame.
        .sensoryFeedback(.selection, trigger: model.channel) { _, channel in !model.isPlaying && !isPeak(channel) }
        .sensoryFeedback(.impact(weight: .medium), trigger: model.channel) { _, channel in !model.isPlaying && isPeak(channel) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Channel"))
        .accessibilityValue(Text(verbatim: model.spectralReadout?.primary ?? "\(model.channel)"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: model.stepChannel(1)
            case .decrement: model.stepChannel(-1)
            @unknown default: break
            }
        }
    }

    private func x(of channel: Int, _ width: CGFloat) -> CGFloat {
        lastChannel > 0 ? CGFloat(channel) / CGFloat(lastChannel) * width : 0
    }
}

/// The cube's mean spectrum, scaled to the strip; blank channels leave gaps.
/// Its own view: it does not change with the channel.
private struct iOSScrubberWaveform: View, Equatable {
    let profile: [Float]

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width, height = geometry.size.height
            let finite = profile.filter(\.isFinite)
            if profile.count > 1, let lo = finite.min(), let hi = finite.max(), hi > lo {
                Path { path in
                    var drawing = false
                    for (index, value) in profile.enumerated() {
                        guard value.isFinite else { drawing = false; continue }
                        let point = CGPoint(x: CGFloat(index) / CGFloat(profile.count - 1) * width,
                                            y: height - 4 - CGFloat((value - lo) / (hi - lo)) * (height - 8))
                        if drawing { path.addLine(to: point) } else { path.move(to: point); drawing = true }
                    }
                }
                .stroke(Color.secondary, lineWidth: 1.5)
            }
        }
    }
}
