// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import simd
import OracleKit
@testable import VerbinalKit

/// Plan 95 O5: the numbers people read — positions, the sky under a pixel,
/// velocities — written and read back.
final class NumbersOracleTests: XCTestCase {

    // MARK: - Coordinates

    static let c1 = OracleLaw(
        "O5 C1",
        "A declination written and read back is the same, to half a unit of its last digit: for every d in [−90°, 90°], "
            + "every number of second digits and both styles.",
        authority: "Sexagesimal: \"Formatting rounds to a whole number of the smallest printed unit first and derives "
            + "every field from that integer, so a carry propagates\"")

    static let c2 = OracleLaw(
        "O5 C2",
        "A right ascension written and read back is the same place on the sky, to half a unit of its last digit: for "
            + "every angle, every number of second digits and both styles, around the wrap at 24h too.",
        authority: "Sexagesimal: \"Right ascension wraps into [0h, 24h)\"; plan 95 O5")

    struct Written: CustomStringConvertible {
        let degrees: Double
        let digits: Int
        let style: Sexagesimal.Style
        var description: String { "\(degrees)° to \(digits) digits, \(style == .colons ? "colons" : "letters")" }
    }

    /// Where a carry or a sign is decided: a hair below a whole second,
    /// minute or degree, and the half-way points.
    static func written(_ range: ClosedRange<Double>, specials: [Double]) -> Gen<Written> {
        Gen<Double>.double(range, specials: specials).flatMap { degrees in
            Gen<Int>.int(0...3).flatMap { digits in
                Gen<Bool>.bool.map { Written(degrees: degrees, digits: digits, style: $0 ? .colons : .letters) }
            }
        }
    }

    static let declinationSpecials: [Double] = [-0.5, 0.5, -0.05 / 3600, -0.04 / 3600, 59.99996 / 3600, 1 - 0.00004 / 3600,
                                               -1 + 0.00004 / 3600, 89.9999999, -89.9999999, 30 + 59.999999 / 60]
    static let rightAscensionSpecials: [Double] = [359.99999999, -0.000000001, 360, -360, 15 - 0.0000001, 14.999999999,
                                                  180 + 1e-10, 719.99999999]

    func testC1ADeclinationWrittenAndReadIsTheSame() async {
        let cases = [OracleCase<Written>("−0°30′, colons", Written(degrees: -0.5, digits: 1, style: .colons)),
                     OracleCase("a hair below a minute, which carries", Written(degrees: 59.99996 / 3600, digits: 1, style: .letters))]
        await Oracle.run(Self.c1, in: self, histories: Self.written(-90...90, specials: Self.declinationSpecials), cases: cases,
                         runs: 2000, describe: \.description) { written, _ in
            let text = try XCTUnwrap(Sexagesimal.formatDMS(degrees: written.degrees, secondDigits: written.digits, style: written.style))
            try Self.compare(declination: written, text: text, back: Sexagesimal.declination(text))
        }
    }

    func testC2ARightAscensionWrittenAndReadIsTheSame() async {
        let cases = [OracleCase<Written>("a hair below 24h", Written(degrees: 359.99999999, digits: 2, style: .colons)),
                     OracleCase("below zero", Written(degrees: -0.000000001, digits: 3, style: .letters))]
        await Oracle.run(Self.c2, in: self, histories: Self.written(-720...720, specials: Self.rightAscensionSpecials),
                         cases: cases, runs: 2000, describe: \.description) { written, _ in
            let text = try XCTUnwrap(Sexagesimal.formatHMS(degrees: written.degrees, secondDigits: written.digits, style: written.style))
            try Self.compare(rightAscension: written, text: text, back: Sexagesimal.rightAscension(text))
        }
    }

    static func half(_ digits: Int) -> Double { 0.5 * pow(10, -Double(digits)) }

    static func compare(declination written: Written, text: String, back: Double?) throws {
        guard let back else {
            throw OracleViolation(what: "A declination Verbinal wrote that it cannot read", expected: "a number", observed: text)
        }
        let allowed = half(written.digits) / 3600 + 1e-12
        try Oracle.require(abs(back - written.degrees) <= allowed, "Read back within half a unit of the last digit",
                           observed: "\(text) is \(back)°, \(abs(back - written.degrees) * 3600)″ from \(written.degrees)°")
        try Oracle.require(!(text.hasPrefix("-") && back == 0), "No minus sign on a value that rounds to zero", observed: text)
    }

    static func compare(rightAscension written: Written, text: String, back: Double?) throws {
        guard let back else {
            throw OracleViolation(what: "A right ascension Verbinal wrote that it cannot read", expected: "a number", observed: text)
        }
        try Oracle.require((0..<360).contains(back), "Read back in [0h, 24h)", observed: "\(text) is \(back)°")
        let wrapped = written.degrees.truncatingRemainder(dividingBy: 360)
        let apart = abs(back - (wrapped < 0 ? wrapped + 360 : wrapped))
        let around = min(apart, 360 - apart)
        try Oracle.require(around <= half(written.digits) * 15 / 3600 + 1e-12, "Read back within half a unit of the last digit",
                           observed: "\(text) is \(back)°, \(around * 3600 / 15) s from \(written.degrees)°")
    }

    func testC1AndC2ChecksRejectWrongAnswers() {
        let dec = Written(degrees: 12.5, digits: 1, style: .colons)
        Oracle.calibrate("C1: a declination a unit off") { try Self.compare(declination: dec, text: "+12:30:00.1", back: 12.5 + 0.1 / 3600) }
        Oracle.calibrate("C1: one it cannot read") { try Self.compare(declination: dec, text: "+12:30:60.0", back: nil) }
        Oracle.calibrate("C1: minus zero") {
            try Self.compare(declination: Written(degrees: -0.01 / 3600, digits: 1, style: .colons), text: "-00:00:00.0", back: 0)
        }
        XCTAssertNil(Oracle.rejection { try Self.compare(declination: dec, text: "+12:30:00.0", back: 12.5) })
        let ra = Written(degrees: 359.999999, digits: 2, style: .colons)
        Oracle.calibrate("C2: 24h, not 0h") { try Self.compare(rightAscension: ra, text: "24:00:00.00", back: 360) }
        Oracle.calibrate("C2: an hour off") {
            try Self.compare(rightAscension: Written(degrees: 15, digits: 2, style: .colons), text: "02:00:00.00", back: 30)
        }
        XCTAssertNil(Oracle.rejection { try Self.compare(rightAscension: ra, text: "00:00:00.00", back: 0) })
    }

    // MARK: - The sky under a pixel

    static let w1 = OracleLaw(
        "O5 W1",
        "A pixel taken to the sky and back is the same pixel, to a millionth of a pixel: for each projection Verbinal "
            + "reads (TAN, SIN, STG, ZEA, and the linear fallback), with SIP or without, every reference and CD matrix, "
            + "and every pixel the projection has a place on the sky for.",
        authority: "FITSWCSTransform: pixelToWorld and worldToPixel, Calabretta & Greisen 2002 (Paper II); "
            + "SIPDistortion.distortedOffsets: \"to 1e-9 px\"",
        limits: ["A pixel whose plane point is past the projection's edge (SIN beyond 90°, ZEA past the antipode) is shown "
                 + "by the linear fallback, and has no way back: not drawn."])

    struct Grid: CustomStringConvertible {
        let projection: String
        let crval: (Double, Double)
        let crpix: (Double, Double)
        let scale: Double
        let rotation: Double
        let flip: Bool
        let sip: Double
        let pixel: (Double, Double)

        var transform: FITSWCSTransform {
            let c = cos(rotation * .pi / 180), s = sin(rotation * .pi / 180)
            let cd = simd_double2x2(rows: [simd_double2((flip ? -1 : 1) * scale * c, -scale * s),
                                           simd_double2((flip ? -1 : 1) * scale * s, scale * c)])
            let distortion = sip == 0 ? nil : SIPDistortion(
                a: [.init(p: 2, q: 0, coefficient: sip), .init(p: 0, q: 2, coefficient: -sip / 2), .init(p: 1, q: 1, coefficient: sip / 3)],
                b: [.init(p: 0, q: 2, coefficient: sip), .init(p: 2, q: 0, coefficient: sip / 4)])
            let suffix = sip == 0 ? "" : "-SIP"
            return FITSWCSTransform(crpix1: crpix.0, crpix2: crpix.1, crval1: crval.0, crval2: crval.1, cd: cd, cdInv: cd.inverse,
                                    ctype1: "RA---\(projection)\(suffix)", ctype2: "DEC--\(projection)\(suffix)", sip: distortion)
        }

        var description: String {
            "\(projection), reference \(crval) at \(crpix), \(scale)°/px turned \(rotation)°\(flip ? " flipped" : "")"
                + "\(sip == 0 ? "" : ", SIP \(sip)"), pixel \(pixel)"
        }
    }

    static let grids: Gen<Grid> = Gen<String>.element(of: ["TAN", "SIN", "STG", "ZEA", "CAR"]).flatMap { projection in
        Gen<Double>.double(0...360, specials: [359.9999]).flatMap { ra in
            Gen<Double>.double(-90...90, specials: [89.9999, -89.9999]).flatMap { dec in
                Gen<Double>.double(1e-5...1e-2).flatMap { scale in
                    Gen<Double>.double(0...360, specials: [90, 180, 270]).flatMap { rotation in
                        Gen<Bool>.bool.flatMap { flip in
                            // Up to HST's: ACS's A_2_0 is near 1e-5 a pixel².
                            Gen<Double>.element(of: [0, 0, 1e-7, -3e-7, 1e-6, -8e-6, 1.2e-5]).flatMap { sip in
                                Gen<Double>.double(-2000...6000).flatMap { x in
                                    Gen<Double>.double(-2000...6000).map { y in
                                        Grid(projection: projection, crval: (ra, dec), crpix: (2048.5, 2048.5), scale: scale,
                                             rotation: rotation, flip: flip, sip: sip, pixel: (x, y))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    func testW1APixelToTheSkyAndBackIsThePixel() async {
        let cases = [OracleCase<Grid>("TAN at the pole", Grid(projection: "TAN", crval: (10, 90), crpix: (2048.5, 2048.5), scale: 1e-3,
                                                               rotation: 30, flip: true, sip: 0, pixel: (5000, -1500))),
                     OracleCase("SIP on TAN", Grid(projection: "TAN", crval: (150, 2), crpix: (2048.5, 2048.5), scale: 1e-4,
                                                   rotation: 0, flip: true, sip: 1e-6, pixel: (4000, 100))),
                     // Found by W1: δ by asin lost digits by the pole, 1.1e-6 px off.
                     OracleCase("TAN at the south pole, 0.036″ a pixel, 0.03° from it",
                                Grid(projection: "TAN", crval: (0, -90), crpix: (2048.5, 2048.5), scale: 1e-5, rotation: 0,
                                     flip: false, sip: 1e-7, pixel: (223.73856463610218, 0)))]
        await Oracle.run(Self.w1, in: self, histories: Self.grids, cases: cases, runs: 3000, describe: \.description) { grid, context in
            let wcs = grid.transform
            guard Self.hasSky(wcs, grid.pixel) else { context.reach("past the projection's edge"); return }
            let sky = wcs.pixelToWorld(x: grid.pixel.0, y: grid.pixel.1)
            try Self.compare(grid.pixel, back: wcs.worldToPixel(ra: sky.ra, dec: sky.dec), sky: sky)
        }
    }

    /// Whether the projection has a place on the sky for the pixel.
    static func hasSky(_ wcs: FITSWCSTransform, _ pixel: (Double, Double)) -> Bool {
        guard wcs.projection != .linear else { return true }
        let offset = (u: pixel.0 - wcs.crpix1, v: pixel.1 - wcs.crpix2)
        let corrected = wcs.sip?.correct(u: offset.u, v: offset.v) ?? offset
        let plane = wcs.cd * simd_double2(corrected.u, corrected.v)
        return FITSWCSTransform.deproject(xi: plane.x, eta: plane.y, crval1: wcs.crval1, crval2: wcs.crval2,
                                          projection: wcs.projection) != nil
    }

    static func compare(_ pixel: (Double, Double), back: (x: Double, y: Double)?, sky: (ra: Double, dec: Double)) throws {
        guard let back else {
            throw OracleViolation(what: "A pixel's sky place that has no pixel", expected: "\(pixel)", observed: "nil from \(sky)")
        }
        let off = max(abs(back.x - pixel.0), abs(back.y - pixel.1))
        try Oracle.require(off <= 1e-6, "Back to the same pixel", observed: "\(back), \(off) px from \(pixel), by \(sky)")
    }

    func testW1ChecksRejectWrongAnswers() {
        Oracle.calibrate("W1: a pixel off by a hundredth") { try Self.compare((10, 20), back: (10.01, 20), sky: (1, 2)) }
        Oracle.calibrate("W1: no pixel back") { try Self.compare((10, 20), back: nil, sky: (1, 2)) }
        XCTAssertNil(Oracle.rejection { try Self.compare((10, 20), back: (10 + 1e-8, 20), sky: (1, 2)) })
    }

    // MARK: - Velocities (plan 64)

    static let v1 = OracleLaw(
        "O5 V1",
        "A velocity axis gives back what it was given: for every rest, convention, offset and frame, a wavelength taken "
            + "to the axis and back is the same to a part in 10⁹, and so is a velocity the convention has a wavelength for.",
        authority: "Plan 64; Doppler: the radio, optical and relativistic definitions (VRAD, VOPT, VELO)")

    static let v2 = OracleLaw(
        "O5 V2",
        "The LSRK correction is the Sun's 20 km/s toward the apex, along the line of sight: +20 km/s toward the apex, "
            + "−20 km/s away from it, and opposite for opposite directions.",
        authority: "RestFrames.lsrkCorrection: \"the Sun moves 20 km/s toward 18h, +30° (B1900), as astropy's LSRK and "
            + "Starlink AST define it\"")

    static let v3 = OracleLaw(
        "O5 V3",
        "A velocity axis kept by its id — in a project, a mark's line — reads back as the same axis, whatever the line is "
            + "called.",
        authority: "SpectralUnit.velocity(_:): \"Its id holds\" what it is a velocity from; plan 65 (a line the person "
            + "marked, by its words)")

    struct Axis: CustomStringConvertible {
        let unit: SpectralUnit
        let value: Double
        var description: String { "\(unit.id): \(value)" }
    }

    static let axes: Gen<Axis> = Gen<VelocityConvention>.element(of: VelocityConvention.allCases).flatMap { convention in
        Gen<Double>.double(1e-7...1e-1).flatMap { rest in
            Gen<Double>.double(-40_000...40_000).flatMap { offset in
                Gen<String>.element(of: ["LSRK", "BARYCENT", "TOPOCENT", "heliocentric"]).flatMap { frame in
                    Gen<String>.text.flatMap { line in
                        Gen<Bool>.bool.flatMap { named in
                            Gen<Double>.double(-299_792.458...299_792.458, specials: [0, -1e-9]).map { value in
                                Axis(unit: .velocity(.init(rest: rest, convention: convention, offset: offset, frame: frame,
                                                           line: named ? line : nil)), value: value)
                            }
                        }
                    }
                }
            }
        }
    }

    func testV1AVelocityAxisGivesBackWhatItWasGiven() async {
        func light(_ sign: Double) -> Axis {
            Axis(unit: .velocity(.init(rest: 6.563e-7, convention: .relativistic, offset: 0, frame: "LSRK", line: nil)),
                 value: sign * 299_792.458)
        }
        // Found by the gap check: no history reached the speed of light, where the relativistic convention has no
        // wavelength to give.
        let cases = [OracleCase("the speed of light, away, relativistic", light(1)),
                     OracleCase("the speed of light, toward, relativistic", light(-1))]
        await Oracle.run(Self.v1, in: self, histories: Self.axes, cases: cases, runs: 3000, describe: \.description) { axis, context in
            let metres = axis.unit.metres(axis.value)
            if Self.conventionHasWavelength(axis) { try Self.compare(wavelengthGiven: metres) }
            if let metres {
                context.reach("a velocity with a wavelength")
                let back = axis.unit.value(fromMetres: metres)
                try Self.compare(velocity: axis.value, metres: metres, back: back, again: back.flatMap { axis.unit.metres($0) })
            }
        }
    }

    /// Whether the convention's definition gives `axis`'s velocity a wavelength: radio below the speed of light,
    /// optical above minus it, relativistic between.
    static func conventionHasWavelength(_ axis: Axis) -> Bool {
        guard let velocity = axis.unit.velocity else { return false }
        let c = 299_792_458.0
        let speed = axis.value * 1000 - velocity.offset
        return switch velocity.convention {
        case .radio: speed < c
        case .optical: speed > -c
        case .relativistic: abs(speed) < c
        }
    }

    /// V1's check that a velocity the convention has a wavelength for is taken there, not refused: `metres` is
    /// what it gave.
    static func compare(wavelengthGiven metres: Double?) throws {
        try Oracle.require(metres != nil, "A velocity the convention has a wavelength for is given it", observed: "nothing")
    }

    /// V1's check: `value` km/s gave `metres`; `back` is the velocity those
    /// metres give, and `again` the wavelength that velocity gives.
    static func compare(velocity value: Double, metres: Double, back: Double?, again: Double?) throws {
        guard let back, let again else {
            throw OracleViolation(what: "A wavelength the axis gave that it cannot read back", expected: "\(value) km/s",
                                  observed: "nothing")
        }
        try Oracle.require(abs(back - value) <= 1e-9 * max(1, abs(value)) + 1e-6, "The velocity back",
                           observed: "\(back) km/s for \(value)")
        try Oracle.require(abs(again - metres) <= 1e-9 * metres, "The wavelength back", observed: "\(again) for \(metres)")
    }

    func testV2TheLSRKCorrectionIsTheSunsMotionTowardTheApex() async {
        let apex = RestFrames.lsrkApex
        XCTAssertEqual(RestFrames.lsrkCorrection(rightAscension: apex.rightAscension, declination: apex.declination), 20_000, accuracy: 1e-6)
        XCTAssertEqual(RestFrames.lsrkCorrection(rightAscension: apex.rightAscension + 180, declination: -apex.declination), -20_000,
                       accuracy: 1e-6)
        let directions = Gen<Double>.double(0...360).flatMap { ra in Gen<Double>.double(-90...90).map { (ra, $0) } }
        await Oracle.run(Self.v2, in: self, histories: directions, runs: 2000, describe: { "\($0)" }) { direction, _ in
            try Self.compare(toward: RestFrames.lsrkCorrection(rightAscension: direction.0, declination: direction.1),
                             away: RestFrames.lsrkCorrection(rightAscension: direction.0 + 180, declination: -direction.1))
        }
    }

    /// V2's check: the corrections for a direction and its opposite, in m/s.
    static func compare(toward: Double, away: Double) throws {
        try Oracle.require(abs(toward + away) <= 1e-6, "Opposite for opposite directions", observed: "\(toward) and \(away)")
        try Oracle.require(abs(toward) <= 20_000 + 1e-6, "At most the Sun's 20 km/s", observed: "\(toward)")
    }

    func testV3AVelocityAxisKeptByItsIdReadsBackTheSame() async {
        let cases = [OracleCase<Axis>("a mark's line with a bar in its words", Axis(unit: .velocity(.init(
            rest: 6.563e-7, convention: .optical, offset: 0, frame: "heliocentric", line: "Hα | broad")), value: 0))]
        await Oracle.run(Self.v3, in: self, histories: Self.axes, cases: cases, runs: 2000, describe: \.description) { axis, context in
            if axis.unit.velocity?.line?.contains("|") == true { context.reach("a line with a bar in its words") }
            try Self.compare(read: SpectralUnit.unit(withID: axis.unit.id), axis.unit)
        }
    }

    /// V3's check: the axis read back from `unit`'s id.
    static func compare(read: SpectralUnit?, _ unit: SpectralUnit) throws {
        try Oracle.check(read, unit, "The axis read back from its id")
    }

    func testV1ToV3ChecksRejectWrongAnswers() throws {
        let metres = 6.563e-7
        XCTAssertNil(Oracle.rejection { try Self.compare(velocity: 100, metres: metres, back: 100, again: metres) })
        Oracle.calibrate("V1: a km/s off") { try Self.compare(velocity: 100, metres: metres, back: 101, again: metres) }
        Oracle.calibrate("V1: the wavelength a part in 10⁶ off") {
            try Self.compare(velocity: 100, metres: metres, back: 100, again: metres * (1 + 1e-6))
        }
        Oracle.calibrate("V1: nothing back") { try Self.compare(velocity: 100, metres: metres, back: nil, again: nil) }
        XCTAssertNil(Oracle.rejection { try Self.compare(wavelengthGiven: metres) })
        Oracle.calibrate("V1: a velocity refused") { try Self.compare(wavelengthGiven: nil) }
        XCTAssertNil(Oracle.rejection { try Self.compare(toward: 12_000, away: -12_000) })
        Oracle.calibrate("V2: the same sign both ways") { try Self.compare(toward: 12_000, away: 12_000) }
        Oracle.calibrate("V2: more than the Sun's 20 km/s") { try Self.compare(toward: 25_000, away: -25_000) }
        let axis = SpectralUnit.velocity(.init(rest: metres, convention: .optical, offset: 0, frame: "heliocentric", line: "Hα | broad"))
        let other = SpectralUnit.velocity(.init(rest: metres, convention: .radio, offset: 0, frame: "heliocentric", line: "Hα | broad"))
        XCTAssertNil(Oracle.rejection { try Self.compare(read: axis, axis) })
        Oracle.calibrate("V3: the axis lost (P9)") { try Self.compare(read: nil, axis) }
        Oracle.calibrate("V3: another convention") { try Self.compare(read: other, axis) }
    }
}
