// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import XCTest

/// Plan 23's guarantee that no request goes unrecorded: the app sends
/// through `URLSession.recordedData(for:)` / `recordedDownload(for:)` or
/// `NetworkClient`, and a raw `URLSession` send anywhere else fails here.
///
/// It reads the sources, so it lives in the package's tests, which run
/// outside the app's sandbox.
final class RequestRecordingCoverageTests: XCTestCase {

    /// The only files a raw send may sit in, from the repository's root: the
    /// recorded wrappers themselves, and `NetworkClient`, whose sends each run
    /// inside `ledger.send`.
    private static let recordedPlaces: Set<String> = [
        "shared/VerbinalKit/Sources/VerbinalKit/Networking/RequestLedger.swift",
        "shared/VerbinalKit/Sources/VerbinalKit/Networking/NetworkClient.swift"
    ]

    /// `data(for:)`, `download(for:)`, `upload(for:…)`, `bytes(for:)`,
    /// `data(from:)` …, and the task-making forms — across line breaks.
    static let rawSend = try! NSRegularExpression(
        pattern: #"\.(data|download|upload|bytes)\(\s*(for|from):|\.(dataTask|downloadTask|uploadTask|webSocketTask|streamTask)\(\s*with"#)

    func testNoRequestIsSentOutsideTheRecordedPlaces() throws {
        let repository = RecipesFolder.repository
        let roots = ["Verbinal", "shared/VerbinalKit/Sources"].map { repository.appendingPathComponent($0) }
        var sources = 0
        var places: Set<String> = []
        var unrecorded: [String] = []
        for root in roots {
            let files = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
            for case let file as URL in files where file.pathExtension == "swift" {
                sources += 1
                let path = file.path.replacingOccurrences(of: repository.path + "/", with: "")
                if Self.recordedPlaces.contains(path) {
                    places.insert(path)
                    continue
                }
                // Comments and strings may name the APIs.
                let code = try XCTUnwrap(Self.code(of: try String(contentsOf: file, encoding: .utf8)),
                                         "the scan lost its place in \(path)")
                let range = NSRange(code.startIndex..., in: code)
                for match in Self.rawSend.matches(in: code, range: range) {
                    let line = code[..<Range(match.range, in: code)!.lowerBound].filter { $0 == "\n" }.count + 1
                    unrecorded.append("\(path):\(line)")
                }
            }
        }
        XCTAssertGreaterThan(sources, 300, "the sources were not found — did the layout change?")
        XCTAssertEqual(places, Self.recordedPlaces, "a recorded place has moved")
        XCTAssertTrue(unrecorded.isEmpty, """
            Requests sent outside the request ledger — send with `recordedData(for:)` or \
            `recordedDownload(for:)`, so the session log sees them (plan 23): \(unrecorded)
            """)
    }

    /// `source` without its comments and the text of its strings, lines kept; code interpolated in a string
    /// stays. Nil when the end is not reached in plain code: a bare regex literal with a quote in it would do
    /// that, and hide what follows.
    static func code(of source: String) -> String? {
        enum Place {
            case code(parentheses: Int)
            case string(hashes: Int, quotes: Int)
        }
        let text = Array(source)
        var places: [Place] = [.code(parentheses: 0)]
        var kept: [Character] = []
        var comments = 0, i = 0
        func starts(_ what: String, at from: Int) -> Bool {
            from + what.count <= text.count && zip(what, text[from...]).allSatisfy(==)
        }
        while i < text.count {
            let c = text[i]
            if comments > 0 {
                if starts("/*", at: i) { comments += 1; i += 2 } else if starts("*/", at: i) { comments -= 1; i += 2 } else {
                    if c.isNewline { kept.append("\n") }
                    i += 1
                }
                continue
            }
            switch places[places.count - 1] {
            case .code(let parentheses):
                var hashes = 0
                while i + hashes < text.count, text[i + hashes] == "#" { hashes += 1 }
                if starts("//", at: i) {
                    while i < text.count, !text[i].isNewline { i += 1 }
                } else if starts("/*", at: i) {
                    comments = 1
                    i += 2
                } else if starts("\"", at: i + hashes) {
                    let quotes = starts("\"\"\"", at: i + hashes) ? 3 : 1
                    places.append(.string(hashes: hashes, quotes: quotes))
                    i += hashes + quotes
                } else {
                    if c == "(" { places[places.count - 1] = .code(parentheses: parentheses + 1) }
                    if c == ")" {
                        if parentheses == 0, places.count > 1 {
                            places.removeLast()
                            i += 1
                            continue
                        }
                        places[places.count - 1] = .code(parentheses: parentheses - 1)
                    }
                    kept.append(c)
                    i += 1
                }
            case .string(let hashes, let quotes):
                let closing = String(repeating: "\"", count: quotes) + String(repeating: "#", count: hashes)
                let escape = "\\" + String(repeating: "#", count: hashes)
                if starts(closing, at: i) {
                    places.removeLast()
                    i += closing.count
                } else if starts(escape, at: i) {
                    i += escape.count
                    if starts("(", at: i) { places.append(.code(parentheses: 0)) }
                    if i < text.count, text[i].isNewline { kept.append("\n") }
                    i += 1
                } else {
                    if c.isNewline {
                        if quotes == 1 { return nil }
                        kept.append("\n")
                    }
                    i += 1
                }
            }
        }
        guard places.count == 1, case .code(0) = places[0], comments == 0 else { return nil }
        return String(kept)
    }

    func testTheScanLeavesOutCommentsAndStrings() throws {
        let send = "session.data(for: request)"
        let found = [
            #"let url = "https://x"; try await session.data(for: request)"#,
            "/* a /* nested */ note */ try await session.data(for: request)",
            #"let s = "\(try await session.data(for: request))""#,
        ]
        let notFound = [
            "// \(send)", "/* \(send)\n \(send) */", "let s = \"\(send)\"", "let s = #\"a \" \(send) /*\"#",
            "let s = \"\"\"\n \(send)\n\"\"\"",
        ]
        for (samples, count) in [(found, 1), (notFound, 0)] {
            for sample in samples {
                let code = try XCTUnwrap(Self.code(of: sample), sample)
                XCTAssertEqual(Self.rawSend.numberOfMatches(in: code, range: NSRange(code.startIndex..., in: code)), count, sample)
            }
        }
        XCTAssertNil(Self.code(of: "let r = /\"/"), "a place lost is said")
    }

    /// The scan finds a send however it is written.
    func testTheScanFindsARawSend() {
        let samples = [
            "let (d, r) = try await session.data(for: request)",
            "try await URLSession.shared.data(from: url)",
            "(data, response) = try await session.upload(\n    for: request,\n    fromFile: file)",
            "let task = session.downloadTask(with: request)",
        ]
        for sample in samples {
            let range = NSRange(sample.startIndex..., in: sample)
            XCTAssertEqual(Self.rawSend.numberOfMatches(in: sample, range: range), 1, sample)
        }
        let recorded = "try await session.recordedData(for: request)"
        XCTAssertEqual(Self.rawSend.numberOfMatches(in: recorded, range: NSRange(recorded.startIndex..., in: recorded)), 0)
    }
}
