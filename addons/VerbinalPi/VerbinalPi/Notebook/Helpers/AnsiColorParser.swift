// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
#if os(macOS)
import AppKit
#endif

/// Parses ANSI escape codes in text (error tracebacks) into an attributed string.
enum AnsiColorParser {

    private static let escape = try? NSRegularExpression(pattern: #"\x1b\[([0-9;]*)m"#)

    #if os(macOS)
    /// SGR 30–37 and 90–97. Black and white are the label colours, which can
    /// be read on a light and a dark background alike.
    private static let standardColors: [NSColor] = [
        .labelColor, .systemRed, .systemGreen, .systemYellow,
        .systemBlue, .systemPurple, .systemTeal, .labelColor,
    ]
    private static let brightColors: [NSColor] = [.secondaryLabelColor] + standardColors.dropFirst()

    private static let regularFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private static let boldFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .bold)

    private struct Style {
        var color: NSColor = .labelColor
        var isBold = false

        /// Apply the parameters of one SGR sequence.
        mutating func apply(_ parameters: String) {
            // An empty parameter is 0, so "ESC[m" resets.
            let codes = parameters.split(separator: ";", omittingEmptySubsequences: false).map { Int($0) ?? 0 }
            var i = 0
            while i < codes.count {
                switch codes[i] {
                case 0: self = Style()
                case 1: isBold = true
                case 22: isBold = false
                case 30...37: color = standardColors[codes[i] - 30]
                case 90...97: color = brightColors[codes[i] - 90]
                case 39: color = .labelColor
                case 38, 48:
                    // 256-colour and truecolour: the numbers that follow are the
                    // colour, not codes of their own. Only the first 16 are shown.
                    let kind = i + 1 < codes.count ? codes[i + 1] : 0
                    if codes[i] == 38 {
                        let index = kind == 5 && i + 2 < codes.count ? codes[i + 2] : -1
                        switch index {
                        case 0..<8: color = standardColors[index]
                        case 8..<16: color = brightColors[index - 8]
                        default: color = .labelColor
                        }
                    }
                    i += kind == 5 ? 2 : kind == 2 ? 4 : 0
                default: break
                }
                i += 1
            }
        }
    }

    /// Parse ANSI escape codes and return a colored NSAttributedString.
    static func parse(_ text: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        var style = Style()
        let nsText = text as NSString
        var lastEnd = 0

        func append(upTo end: Int) {
            guard end > lastEnd else { return }
            let segment = nsText.substring(with: NSRange(location: lastEnd, length: end - lastEnd))
            result.append(NSAttributedString(string: segment, attributes: [
                .foregroundColor: style.color,
                .font: style.isBold ? boldFont : regularFont,
            ]))
        }

        let matches = escape?.matches(in: text, range: NSRange(location: 0, length: nsText.length)) ?? []
        for match in matches {
            append(upTo: match.range.location)
            lastEnd = NSMaxRange(match.range)
            style.apply(nsText.substring(with: match.range(at: 1)))
        }
        append(upTo: nsText.length)

        return result
    }
    #endif

    /// Strip all ANSI escape codes, returning plain text.
    static func strip(_ text: String) -> String {
        let all = NSRange(location: 0, length: (text as NSString).length)
        return escape?.stringByReplacingMatches(in: text, range: all, withTemplate: "") ?? text
    }
}
