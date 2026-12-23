// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A CAOM publisher ID, `ivo://cadc.nrc.ca/COLLECTION?OBSERVATION/PRODUCT`
/// (or its `caom:COLLECTION/OBSERVATION/PRODUCT` form), read into its parts
/// — what an observation is called when nothing else about it is known.
public struct PublisherID: Equatable, Sendable {
    public let collection: String
    public let observationID: String
    public let productID: String

    /// Nil for text that is not an `ivo://…/COLLECTION?OBS/PRODUCT` or
    /// `caom:COLLECTION/OBS/PRODUCT` URI.
    public init?(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let collection: String
        let rest: [String]
        if trimmed.lowercased().hasPrefix("caom:") {
            let parts = trimmed.dropFirst("caom:".count)
                .split(separator: "/", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 2 else { return nil }
            collection = parts[0]
            rest = Array(parts.dropFirst())
        } else {
            guard trimmed.lowercased().hasPrefix("ivo://"),
                  let query = trimmed.firstIndex(of: "?") else { return nil }
            // The first part is the authority, never the collection.
            let path = trimmed[..<query].dropFirst("ivo://".count)
                .split(separator: "/", omittingEmptySubsequences: false)
            guard let authority = path.first, !authority.isEmpty else { return nil }
            // CADC's mirrors of HST and JWST end in `/mirror`: the collection is before it.
            collection = path.dropFirst().last { !$0.isEmpty && $0.lowercased() != "mirror" }.map(String.init) ?? ""
            rest = trimmed[trimmed.index(after: query)...]
                .split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        }
        guard !collection.isEmpty, let observation = rest.first, !observation.isEmpty else { return nil }
        self.collection = collection
        observationID = observation
        productID = rest.count > 1 ? rest[1] : ""
    }

    /// The publisher ID of another plane of the same observation: `text` with
    /// its product in place of this one's (plan 30 D) — `…HST?of4302010/of4302010-CALIBRATED`
    /// and `of4302010-PRODUCT` give `…HST?of4302010/of4302010-PRODUCT`.
    public static func sibling(of text: String, product: String) -> String? {
        let product = product.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let id = PublisherID(text), !product.isEmpty, !product.contains("/") else { return nil }
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if id.productID.isEmpty {
            while trimmed.hasSuffix("/") { trimmed.removeLast() }
            return trimmed + "/" + product
        }
        guard trimmed.hasSuffix("/" + id.productID) else { return nil }
        return String(trimmed.dropLast(id.productID.count)) + product
    }

    /// Why `text` is not a publisher ID, the form one takes, and — for the
    /// slash form some tables print, `ivo://cadc.nrc.ca/CFHT/1525350` — the
    /// ID it most likely means.
    public static func malformed(_ text: String) -> String {
        let message = "\"\(text)\" is not a publisher ID: one is ivo://cadc.nrc.ca/COLLECTION?OBSERVATION/PRODUCT"
        return likely(text).map { message + " — did you mean \($0)?" } ?? message
    }

    /// The publisher ID a slash form most likely means —
    /// `ivo://cadc.nrc.ca/CFHT/1525350` is `ivo://cadc.nrc.ca/CFHT?1525350` —
    /// nil for any other text. A record saved under the slash form was
    /// never looked up in the archive (plan 19 R3).
    public static func likely(_ text: String) -> String? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme?.lowercased() == "ivo",
              url.query == nil, let host = url.host else { return nil }
        let path = url.path.split(separator: "/").map(String.init)
        guard path.count >= 2 else { return nil }
        let collection = path[path.count - 2], observation = path[path.count - 1]
        let prefix = path.dropLast(2).map { "/\($0)" }.joined()
        return "ivo://\(host)\(prefix)/\(collection)?\(observation)"
    }
}
