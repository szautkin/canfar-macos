// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// The two nbformat conventions the notebook writes by.
enum NotebookParser {

    /// Generate an 8-character hex cell ID (Jupyter convention).
    static func generateCellId() -> String {
        let bytes = (0..<4).map { _ in UInt8.random(in: 0...255) }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// Split text into nbformat source lines (each ending with \n except last).
    static func splitSourceLines(_ text: String) -> [String] {
        // By scalar: "\r\n" is one Character, which is not equal to "\n".
        let scalars = text.unicodeScalars
        var lines: [String] = []
        var start = scalars.startIndex
        for i in scalars.indices where scalars[i] == "\n" {
            let next = scalars.index(after: i)
            lines.append(String(scalars[start..<next]))
            start = next
        }
        if start < scalars.endIndex {
            lines.append(String(scalars[start...]))
        }
        return lines
    }
}
