// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os

/// RFC 4180 compliant CSV parser for TAP query responses.
enum CSVParser {

    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "CSVParser")

    /// Parse a complete CSV string into headers and rows.
    /// The first line that is not blank is the header row; a row of another
    /// width than the header is left out, and counted in the log.
    static func parse(_ csv: String) -> (headers: [String], rows: [[String]]) {
        var records = records(in: csv)
        guard !records.isEmpty else { return ([], []) }
        let headers = records.removeFirst()
        let rows = records.filter { $0.count == headers.count }
        if rows.count < records.count {
            logger.warning("Left out \(records.count - rows.count) CSV row(s) that do not have the header's \(headers.count) fields")
        }
        return (headers, rows)
    }

    /// Clean a header string: remove quotes, dots, spaces, and lowercase.
    static func cleanHeader(_ header: String) -> String {
        header
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: .whitespaces)
            .lowercased()
    }

    // MARK: - Private

    /// The records and their fields; blank lines are not records. A quote
    /// opens a quoted field only where a field starts — elsewhere it is part
    /// of the value (`5" pipe`). Quoted text is kept as it is, commas, line
    /// breaks and spaces included; an unquoted field is trimmed.
    private static func records(in text: String) -> [[String]] {
        var records: [[String]] = []
        var fields: [String] = []
        var field = ""
        var quoted = false
        var inQuotes = false
        var closed = false  // the character before was a quoted field's quote

        func endField() {
            fields.append(quoted ? field : field.trimmingCharacters(in: .whitespaces))
            field = ""
        }
        func endRecord() {
            let blank = fields.isEmpty && !quoted && field.allSatisfy(\.isWhitespace)
            endField()
            if !blank { records.append(fields) }
            fields = []
            quoted = false
        }

        // A byte-order mark is not part of the first name.
        for char in text.unicodeScalars.first == "\u{FEFF}" ? String(text.unicodeScalars.dropFirst()) : text {
            let afterQuote = closed
            closed = false
            if inQuotes {
                if char == "\"" { inQuotes = false; closed = true } else { field.append(char) }
                continue
            }
            switch char {
            case "\"" where afterQuote:  // "" inside quotes is one quote
                field.append(char)
                inQuotes = true
            case "\"" where !quoted && field.allSatisfy(\.isWhitespace):
                field = ""
                quoted = true
                inQuotes = true
            case ",":
                endField()
                quoted = false
            case "\n", "\r\n":  // CR+LF is one Character
                endRecord()
            case "\r":
                continue
            default:
                if !(quoted && char.isWhitespace) { field.append(char) }
            }
        }
        endRecord()
        return records
    }
}
