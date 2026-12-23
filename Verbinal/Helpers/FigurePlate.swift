// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

// iOS draws the same plate for a shared figure (plan 90).
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

/// The face a figure's words are set in. Serif is STIX Two, the journals'
/// face, where the Mac has it: the system serif has no superscript minus,
/// and "erg s⁻¹" printed with gaps (2026-11-04).
enum FigureFace: String, CaseIterable, Identifiable {
    case sans, mono, serif

    var id: String { rawValue }
    var design: Font.Design { self == .mono ? .monospaced : (self == .serif ? .serif : .default) }

    func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        switch self {
        case .serif where Self.hasSTIX:
            return .custom("STIX Two Text", fixedSize: size).weight(weight)
        case .serif: return .system(size: size, weight: weight, design: .serif)
        case .mono: return .system(size: size, weight: weight, design: .monospaced)
        case .sans: return .system(size: size, weight: weight)
        }
    }

    /// Whether the face is installed does not depend on the size: asked once.
    private static let hasSTIX: Bool = {
        #if os(macOS)
        NSFont(name: "STIX Two Text", size: 12) != nil
        #else
        UIFont(name: "STIX Two Text", size: 12) != nil
        #endif
    }()
}

/// How a plate's words are drawn: the ink of a viewer's export style.
struct FigureInk {
    let main: Color
    let secondary: Color
    let line: Color
    /// Clear when the background is transparent.
    let background: Color
    let face: FigureFace
    let scale: Double

    func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { face.font(size * scale, weight) }
}

/// Every viewer's exported figure in one form (the person's review,
/// 2026-11-04: "consistent form and attributes… missed app name? export
/// context"). At the top, its title and what it is, with the file and
/// when the figure was made on the right; the figure; then what it shows,
/// as labelled values — what of it was exported among them — and Verbinal
/// named at the bottom right. Without annotations, the figure alone.
struct FigurePlate<Figure: View, Bar: View>: View {
    let title: String
    /// Under the title: the telescope and instrument, a channel.
    let lines: [String]
    let file: String
    let made: String
    /// What the figure shows: each label, already in the person's language, and its value.
    let legend: [(String, String)]
    /// Where the data came from, in one line (plan 56); nil when unknown.
    var source: String?
    let ink: FigureInk
    let annotate: Bool
    let width: CGFloat
    @ViewBuilder var figure: Figure
    /// Over the legend: a colour bar, when the figure has one.
    @ViewBuilder var bar: Bar

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if annotate {
                header.padding(16)
                rule
            }
            figure
            if annotate {
                rule
                footer.padding(16)
            }
        }
        .frame(width: width)
        .background(ink.background)
    }

    private var rule: some View { Rectangle().fill(ink.line).frame(height: 1) }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(ink.font(18, .semibold)).foregroundStyle(ink.main)
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line).font(ink.font(11.5)).foregroundStyle(ink.secondary)
                }
            }
            Spacer(minLength: 16)
            VStack(alignment: .trailing, spacing: 3) {
                if !file.isEmpty { Text(file).font(ink.font(10.5)).foregroundStyle(ink.secondary) }
                Text(made).font(ink.font(10.5)).foregroundStyle(ink.secondary)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            bar
            FlowLayout(spacing: 20) {
                ForEach(Array(legend.enumerated()), id: \.offset) { _, entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.0).font(ink.font(9, .medium)).foregroundStyle(ink.secondary)
                        Text(entry.1).font(ink.font(10.5)).foregroundStyle(ink.main)
                    }
                }
            }
            HStack(alignment: .lastTextBaseline, spacing: 16) {
                if let source {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Source").font(ink.font(9, .medium)).foregroundStyle(ink.secondary)
                        Text(source).font(ink.font(10.5)).foregroundStyle(ink.main)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                Spacer(minLength: 16)
                Text(FigureAttribution.text).font(ink.font(9)).foregroundStyle(ink.secondary)
            }
        }
    }
}

extension FigurePlate where Bar == EmptyView {
    init(title: String, lines: [String], file: String, made: String, legend: [(String, String)], source: String?,
         ink: FigureInk, annotate: Bool, width: CGFloat, @ViewBuilder figure: () -> Figure) {
        self.init(title: title, lines: lines, file: file, made: made, legend: legend, source: source, ink: ink,
                  annotate: annotate, width: width, figure: figure, bar: { EmptyView() })
    }
}

/// Where a figure was exported from: Verbinal and its version, on every plate.
enum FigureAttribution {
    static var text: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        return String(localized: "Exported from Verbinal \(version)").trimmingCharacters(in: .whitespaces)
    }

    /// When a figure was made, as its plate says it.
    static func made(_ date: Date = .now) -> String { date.formatted(date: .abbreviated, time: .shortened) }
}
