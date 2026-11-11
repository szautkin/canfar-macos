// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Sesame, CDS's name resolver, at a mirror (plan 58 C): asked when CADC's own
/// resolver cannot place a name. Its XML answer (`-oxp`), the first resolver
/// that placed it: SIMBAD, then NED, then VizieR (`SNV`).
public enum Sesame {
    public struct Found: Sendable, Equatable {
        public let raDeg: Double
        public let decDeg: Double
        /// SIMBAD's object type, as a hint: `SB*`, `G`, …
        public let objectType: String?
        /// Which resolver placed it: "Simbad".
        public let resolver: String
    }

    /// `{base}/-oxp/SNV?{name}`.
    public static func url(base: String, name: String) -> URL? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?#")))
        else { return nil }
        return URL(string: (base.hasSuffix("/") ? String(base.dropLast()) : base) + "/-oxp/SNV?" + encoded)
    }

    /// The place the answer gives, or nil when nothing was found.
    public static func parse(_ xml: String) -> Found? {
        guard let block = firstResolver(in: xml),
              let ra = value("jradeg", in: block.body).flatMap(Double.init),
              let dec = value("jdedeg", in: block.body).flatMap(Double.init),
              (0..<360).contains(ra), (-90...90).contains(dec) else { return nil }
        // "Sc=Simbad (CDS, via client/server)" → "Simbad".
        let name = block.name.split(separator: "=").last.map(String.init)?
            .split(separator: "(").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? block.name
        return Found(raDeg: ra, decDeg: dec, objectType: value("otype", in: block.body), resolver: name)
    }

    private static func firstResolver(in xml: String) -> (name: String, body: String)? {
        guard let open = xml.range(of: "<Resolver"),
              let close = xml.range(of: "</Resolver>", range: open.upperBound..<xml.endIndex),
              let tagEnd = xml.range(of: ">", range: open.upperBound..<close.lowerBound) else { return nil }
        let tag = xml[open.upperBound..<tagEnd.lowerBound]
        let name = tag.range(of: "name=\"").flatMap { start in
            tag[start.upperBound...].firstIndex(of: "\"").map { String(tag[start.upperBound..<$0]) }
        } ?? ""
        return (name, String(xml[tagEnd.upperBound..<close.lowerBound]))
    }

    private static func value(_ tag: String, in body: String) -> String? {
        guard let open = body.range(of: "<\(tag)>"), let close = body.range(of: "</\(tag)>", range: open.upperBound..<body.endIndex)
        else { return nil }
        let text = body[open.upperBound..<close.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
