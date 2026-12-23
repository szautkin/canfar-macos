// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// The lines of the lists shown, where they fall on the plot (plan 55 tier
/// 1.2): each at (1 + z), in the spectrum's air or vacuum, in the unit
/// shown. References to check by eye — a line the person accepts becomes a
/// mark of theirs.
struct SpecLineOverlay: Equatable {
    struct Placed: Equatable {
        let name: String
        /// Its rest wavelength in vacuum, metres.
        let rest: Double
        /// Where it is seen, metres, and in the unit shown.
        let observed: Double
        let x: Double
    }

    let lines: [Placed]
    /// Air or vacuum, as drawn.
    let medium: Spectrum1D.Medium

    static let none = SpecLineOverlay(lines: [], medium: .vacuum)

    /// The medium lines are drawn in: the one chosen, else the spectrum's,
    /// else vacuum — what the lists are written in.
    static func medium(chosen: Spectrum1D.Medium?, file: Spectrum1D.Medium?) -> Spectrum1D.Medium {
        chosen ?? (file == .air ? .air : .vacuum)
    }

    static func make(lists: [String], redshift z: Double, medium: Spectrum1D.Medium, unit: SpectralUnit) -> SpecLineOverlay {
        struct Seen: Hashable {
            let name: String
            let rest: Double
        }
        var placed: [Placed] = []
        var seen: Set<Seen> = []
        for list in SpectralLineLists.all where lists.contains(list.id) {
            for line in list.lines {
                guard let observed = line.observed(redshift: z, medium: medium), let x = unit.value(fromMetres: observed),
                      seen.insert(Seen(name: line.name, rest: line.vacuum)).inserted else { continue }
                placed.append(Placed(name: line.name, rest: line.vacuum, observed: observed, x: x))
            }
        }
        return SpecLineOverlay(lines: placed.sorted { $0.x < $1.x }, medium: medium)
    }

    /// The line nearest `x` (unit shown) within `within` of it.
    func nearest(to x: Double, within: Double) -> Placed? {
        lines.min { abs($0.x - x) < abs($1.x - x) }.flatMap { abs($0.x - x) <= within ? $0 : nil }
    }

    /// The velocity, m/s, at which `metres` would be the line `line` — how
    /// far from where z puts it, optical convention (cz).
    static func velocity(of metres: Double, from line: Placed) -> Double {
        PhysicalConstants.codata2018.speedOfLight * (metres / line.observed - 1)
    }
}

extension SpectralLineList {
    /// Its title as the person reads it; the kit's English stays for the tools.
    var localizedTitle: String {
        switch id {
        case "nebular": String(localized: "Nebulae and galaxies")
        case "stellar": String(localized: "Stars and galaxies, absorption")
        case "ultraviolet": String(localized: "Ultraviolet: quasars and hot stars")
        case "infrared": String(localized: "Near-infrared hydrogen and helium")
        case "radio": String(localized: "Radio: molecules and masers")
        default: title
        }
    }
}
