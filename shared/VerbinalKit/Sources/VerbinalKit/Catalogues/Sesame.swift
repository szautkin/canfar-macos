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

    /// The place the answer gives, by the first resolver that has one (one
    /// that found nothing stands before those that did), or nil.
    public static func parse(_ xml: String) -> Found? {
        guard let root = try? XMLTreeElement.parse(Data(xml.utf8)) else { return nil }
        for resolver in root.descendants where resolver.name == "Resolver" {
            guard let ra = value("jradeg", in: resolver).flatMap(Double.init),
                  let dec = value("jdedeg", in: resolver).flatMap(Double.init),
                  (0..<360).contains(ra), (-90...90).contains(dec) else { continue }
            return Found(raDeg: ra, decDeg: dec, objectType: value("otype", in: resolver),
                         resolver: shortName(resolver.attribute("name") ?? ""))
        }
        return nil
    }

    /// "Sc=Simbad (CDS, via client/server)" → "Simbad".
    private static func shortName(_ name: String) -> String {
        let described = name.firstIndex(of: "=").map { name[name.index(after: $0)...] } ?? name[...]
        return described.prefix { $0 != "(" }.trimmingCharacters(in: .whitespaces)
    }

    private static func value(_ tag: String, in resolver: XMLTreeElement) -> String? {
        let text = resolver.elements(tag).first?.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text?.isEmpty == false ? text : nil
    }
}
