// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import AppKit
#endif
import SwiftUI

/// A figure's look, the same for every viewer's export (plan 56 part C —
/// it was written twice, as the FITS and Cube viewers' styles): its theme,
/// face, text colour and scale, and what is drawn on it. Each viewer keeps
/// its own choices of it, under its own keys.
struct FigureStyle: Equatable {
    enum Theme: String, CaseIterable, Identifiable {
        case light, dark
        var id: String { rawValue }
        var background: Color { self == .dark ? Color(white: 0.05) : .white }
        var foreground: Color { self == .dark ? .white : Color(white: 0.08) }
        var secondary: Color { self == .dark ? Color(white: 0.62) : Color(white: 0.42) }
        var line: Color { self == .dark ? Color(white: 0.30) : Color(white: 0.78) }
    }

    /// The header's and legend's ink.
    enum TextColor: String, CaseIterable, Identifiable {
        case auto, white, black, cyan, amber
        var id: String { rawValue }
        func main(_ theme: Theme) -> Color {
            switch self {
            case .auto: return theme.foreground
            case .white: return .white
            case .black: return Color(white: 0.08)
            case .cyan: return Color(red: 0.25, green: 0.70, blue: 0.95)
            case .amber: return Color(red: 0.95, green: 0.60, blue: 0.15)
            }
        }
        func secondary(_ theme: Theme) -> Color {
            self == .auto ? theme.secondary : main(theme).opacity(0.65)
        }
    }

    var theme: Theme = .light
    var font: FigureFace = .sans
    var scale: Double = 1.0
    var annotate = true
    var transparent = false
    var textColor: TextColor = .auto
    /// Draw the figure's marks on it.
    var marks = true

    /// Where a viewer's sheet keeps its choices; its tool reads them too.
    struct Keys {
        let prefix: String
        var theme: String { "\(prefix).theme" }
        var font: String { "\(prefix).font" }
        var scale: String { "\(prefix).scale" }
        var annotate: String { "\(prefix).annotate" }
        var transparent: String { "\(prefix).transparent" }
        var textColor: String { "\(prefix).textColor" }
        var marks: String { "\(prefix).marks" }

        static let fits = Keys(prefix: "fitsExport")
        static let cube = Keys(prefix: "cubeExport")
        /// Spectra keep their own: the FITS viewer's transparent background
        /// turned the person's spectra white on white (2026-11-04).
        static let spec = Keys(prefix: "specExport")
        /// A Spec Viewer analysis run's figure (plan 55 2.9.3b).
        static let analysis = Keys(prefix: "analysisExport")
    }

    /// The choices last made in a viewer's sheet.
    static func stored(_ defaults: UserDefaults = .standard, keys: Keys) -> FigureStyle {
        FigureStyle(
            theme: Theme(rawValue: defaults.string(forKey: keys.theme) ?? "") ?? .light,
            font: FigureFace(rawValue: defaults.string(forKey: keys.font) ?? "") ?? .sans,
            scale: scale(defaults.object(forKey: keys.scale) as? Double),
            annotate: defaults.object(forKey: keys.annotate) as? Bool ?? true,
            transparent: defaults.object(forKey: keys.transparent) as? Bool ?? false,
            textColor: TextColor(rawValue: defaults.string(forKey: keys.textColor) ?? "") ?? .auto,
            marks: defaults.object(forKey: keys.marks) as? Bool ?? true)
    }

    /// The text scales the slider offers.
    static let scales: ClosedRange<Double> = 0.75...1.5

    /// A kept scale, held to the slider's: the plate's every font is multiplied by it.
    private static func scale(_ kept: Double?) -> Double {
        guard let kept, kept.isFinite else { return 1 }
        return min(max(kept, scales.lowerBound), scales.upperBound)
    }

    /// Keeps these choices for the viewer's sheet and its tool.
    func store(_ defaults: UserDefaults = .standard, keys: Keys) {
        defaults.set(theme.rawValue, forKey: keys.theme)
        defaults.set(font.rawValue, forKey: keys.font)
        defaults.set(scale, forKey: keys.scale)
        defaults.set(annotate, forKey: keys.annotate)
        defaults.set(transparent, forKey: keys.transparent)
        defaults.set(textColor.rawValue, forKey: keys.textColor)
        defaults.set(marks, forKey: keys.marks)
    }

    /// What a tool asked for, over the person's last choices.
    func overridden(marks: Bool? = nil, annotate: Bool? = nil, dark: Bool? = nil) -> FigureStyle {
        var style = self
        if let marks { style.marks = marks }
        if let annotate { style.annotate = annotate }
        if let dark { style.theme = dark ? .dark : .light }
        return style
    }

    /// The plate's ink.
    var ink: FigureInk {
        FigureInk(main: textColor.main(theme), secondary: textColor.secondary(theme), line: theme.line,
                  background: transparent ? .clear : theme.background, face: font,
                  scale: scale)
    }
}

/// What every export sheet asks of a figure's look (plan 56 part C): one
/// form for the FITS, Cube and Spec sheets.
struct FigureStyleControls: View {
    @Binding var style: FigureStyle
    /// Marks to draw: the toggle waits for some.
    var hasMarks: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Theme", selection: $style.theme) {
                Text("Journal light").tag(FigureStyle.Theme.light)
                Text("Cockpit dark").tag(FigureStyle.Theme.dark)
            }.pickerStyle(.segmented)
            Picker("Font", selection: $style.font) {
                Text("Sans").tag(FigureFace.sans)
                Text("Mono").tag(FigureFace.mono)
                Text("Serif").tag(FigureFace.serif)
            }.pickerStyle(.segmented)
            Picker("Text color", selection: $style.textColor) {
                Text("Auto").tag(FigureStyle.TextColor.auto)
                Text("White").tag(FigureStyle.TextColor.white)
                Text("Black").tag(FigureStyle.TextColor.black)
                Text("Cyan").tag(FigureStyle.TextColor.cyan)
                Text("Amber").tag(FigureStyle.TextColor.amber)
            }.pickerStyle(.segmented)
            HStack {
                Text("Text scale").font(.callout)
                Slider(value: $style.scale, in: FigureStyle.scales)
                Text(String(format: "%.2f×", style.scale)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            HStack(spacing: 16) {
                Toggle("Annotations (header + legend)", isOn: $style.annotate)
                Toggle("Marks", isOn: $style.marks).disabled(!hasMarks)
                Toggle("Transparent background", isOn: $style.transparent)
            }
            if style.transparent {
                Text("The page shows through: Journal light's dark ink is for a light page, Cockpit dark's light ink for a dark one.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// The style is iOS's too, for a shared figure (plan 90); the sheets that save one are the Mac's.
#if os(macOS)
/// A figure as it will be saved, over a checkerboard where its background
/// is transparent, so what shows through is seen.
struct FigurePreview: View {
    let image: NSImage?
    let transparent: Bool
    /// Why there is nothing to show.
    let empty: LocalizedStringKey

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
                    .background { if transparent { Checkerboard() } }
                    .padding(6)
            } else {
                Text(empty).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 250)
        .background(Color(white: 0.15))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
    }

    /// What shows through a transparent figure, as image editors draw it.
    private struct Checkerboard: View {
        var body: some View {
            Canvas { context, size in
                let side: CGFloat = 8
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.93)))
                var dark = Path()
                for row in 0..<Int((size.height / side).rounded(.up)) {
                    for column in 0..<Int((size.width / side).rounded(.up)) where (row + column).isMultiple(of: 2) {
                        dark.addRect(CGRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side))
                    }
                }
                context.fill(dark, with: .color(Color(white: 0.78)))
            }
            .accessibilityHidden(true)
        }
    }
}

/// The three ways a figure is saved.
struct FigureSaveButtons: View {
    let save: (FigureFile.Format, CGFloat) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button("PNG 2×") { save(.png, 2) }
            Button("PNG 4×") { save(.png, 4) }
            Button("PDF…") { save(.pdf, 1) }
            Spacer()
        }
        .buttonStyle(.borderedProminent)
    }
}

/// A figure written for a tool: to Downloads, under a name with the date
/// and time — the FITS, Cube and Spec tools alike.
enum FigureExport {
    @MainActor
    static func toDownloads<V: View>(_ plate: V, stem: String, format: FigureFile.Format, scale: Double) throws -> URL {
        let dest = DownloadsFolder.timestampedURL(stem: stem, ext: format.rawValue)
        try FigureFile.write(plate, as: format, scale: scale, to: dest)
        return dest
    }
}
#endif
