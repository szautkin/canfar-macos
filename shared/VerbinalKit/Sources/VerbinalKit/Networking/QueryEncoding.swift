// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

public extension URLComponents {
    /// `items` as the query, encoded as CADC's services read it: a `+` in a
    /// value as `%2B`. `URLQueryItem` leaves a `+` as it is, and a service
    /// reads it as a space — "caom:CFHTMEGAPIPE/G007.194.917+27.997" was
    /// answered 400, "contains space(s) — client failed to URL-encode?"
    /// (found 2026-11-09: Research's check of its records failed at every
    /// launch on one).
    mutating func setQueryItemsEncodingPlus(_ items: [URLQueryItem]) {
        queryItems = items
        // Encoding writes a space as %20, never `+`: each `+` left is a value's own.
        percentEncodedQuery = percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    }
}
