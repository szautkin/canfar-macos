// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import VerbinalKit
@testable import Verbinal

extension SodaCutoutSource {
    /// A MegaPipe-like file: CIRCLE and POLYGON, a 0.44° box at (10.68, 41.27).
    static func megaPipe(_ id: String, band: Bool = false) -> SodaCutoutSource {
        SodaCutoutSource(descriptor: SodaDescriptor(
            accessURL: "https://ws-cadc.canfar.net/caom2ops/sync", artifactID: id,
            parameters: band ? ["ID", "CIRCLE", "POLYGON", "BAND"] : ["ID", "CIRCLE", "POLYGON"],
            footprint: .box(ra: 10.68, dec: 41.27, width: 0.44, height: 0.44),
            boundingCircle: .circle(ra: 10.68, dec: 41.27, radius: 0.31),
            bandMin: band ? 4e-7 : nil, bandMax: band ? 6e-7 : nil), wholeFileBytes: 1_600_000_000)
    }
}
