// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Lightweight HTML → plain text converter for notebook outputs.
/// Handles tables, basic formatting. NOT a full HTML parser.
enum SimpleHtmlRenderer {

    private static func rx(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
    }

    /// Style and script bodies are not text: pandas puts a stylesheet above its tables.
    private static let hidden = rx(#"<(style|script)\b[^>]*>[\s\S]*?</\1\s*>"#)
    private static let lineEnd = rx(#"<br\s*/?>|</p>|</tr>"#)
    private static let cellGap = rx(#"</t[dh]>\s*<t[dh][^>]*>"#)
    private static let tag = rx(#"<[^>]+>"#)
    private static let blankLines = rx(#"\n{3,}"#)
    private static let openingTag = rx(#"<[a-z][^>]*>"#)
    private static let entity = rx(#"&(#[0-9]+|#x[0-9a-f]+|amp|lt|gt|nbsp|quot|apos);"#)

    /// Convert HTML to displayable plain text with formatting hints.
    static func render(_ html: String) -> String {
        var text = replace(hidden, in: html, with: "")
        text = replace(lineEnd, in: text, with: "\n")
        // Table cells → tab-separated
        text = replace(cellGap, in: text, with: "\t")
        // Strip all remaining tags
        text = replace(tag, in: text, with: "")
        // Clean up excessive whitespace
        text = replace(blankLines, in: text, with: "\n\n")
        // Last, so that an escaped "<Table>" is not taken for a tag.
        return decodingEntities(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Check if text contains HTML tags.
    static func containsHTML(_ text: String) -> Bool {
        openingTag?.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    private static func replace(_ regex: NSRegularExpression?, in text: String, with template: String) -> String {
        let all = NSRange(location: 0, length: (text as NSString).length)
        return regex?.stringByReplacingMatches(in: text, range: all, withTemplate: template) ?? text
    }

    /// Each entity decoded once: "&amp;lt;" reads "&lt;".
    private static func decodingEntities(_ text: String) -> String {
        let source = text as NSString
        var result = ""
        var end = 0
        for match in entity?.matches(in: text, range: NSRange(location: 0, length: source.length)) ?? [] {
            guard let decoded = character(for: source.substring(with: match.range(at: 1))) else { continue }
            result += source.substring(with: NSRange(location: end, length: match.range.location - end))
            result += decoded
            end = NSMaxRange(match.range)
        }
        return result + source.substring(from: end)
    }

    private static func character(for name: String) -> String? {
        switch name.lowercased() {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "nbsp": return " "
        case "quot": return "\""
        case "apos": return "'"
        case let number:
            let digits = number.dropFirst()
            let value = digits.hasPrefix("x") ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
            return value.flatMap(Unicode.Scalar.init).map { String($0) }
        }
    }
}
