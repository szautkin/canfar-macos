// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// A run's product opens as the spectra it holds (plan 66 piece 0): the
/// table a recipe writes, its meta as astropy writes it, each spectrum its
/// analysis names, and the run that made it.
final class ProductSpectrumTests: XCTestCase {
    /// Normalize continuum's product, as the recipe writes it with astropy.
    static let normalized = """
    # %ECSV 1.0
    # ---
    # datatype:
    # - {name: wavelength, unit: nm, datatype: float64}
    # - {name: flux, unit: Jy, datatype: float64}
    # - {name: uncertainty, unit: Jy, datatype: float64}
    # - {name: continuum, unit: Jy, datatype: float64}
    # - {name: normalized, datatype: float64}
    # - {name: normalized_uncertainty, datatype: float64}
    # - {name: continuum_point, datatype: bool}
    # meta: !!omap
    # - {analysis: spec_normalize_continuum}
    # - {version: 1.1.0}
    # - {run: 20261114-120000-ab12}
    # - {source: hd12345.fits}
    # - {medium: air}
    # - {object: HD 12345}
    # - {date_obs: '2007-07-12T06:16:42.248'}
    # - parameters: {method: spline, knots: 20}
    # - {iterations: 3}
    # schema: astropy-2.0
    wavelength flux uncertainty continuum normalized normalized_uncertainty continuum_point
    500.0 2.0 0.1 2.0 1.0 0.05 True
    500.1 1.0 0.1 2.0 0.5 0.05 False
    500.2 2.2 0.1 2.0 1.1 0.05 True
    """

    /// Stack epochs' product, as one was written on 2026-11-10.
    static let stack = """
    # %ECSV 1.0
    # ---
    # datatype:
    # - {name: wavelength, unit: nm, datatype: float64}
    # - {name: flux, datatype: float64}
    # - {name: uncertainty, datatype: float64}
    # - {name: epochs, datatype: int64}
    # - {name: epoch_1, datatype: float64}
    # - {name: epoch_2, datatype: float64}
    # meta: !!omap
    # - {analysis: spec_stack_epochs}
    # - {version: 1.0.0}
    # - {run: 20261110-020504-c1ef}
    # - sources: [1525350i.fits, 1573200i.fits]
    # - scales: [1.0, 0.9880308211320357]
    # - parameters: {combine: mean, grid: coarsest, scale: true}
    # schema: astropy-2.0
    wavelength flux uncertainty epochs epoch_1 epoch_2
    369.93719482421875 -0.14633555529470685 0.05566422801798492 2 -0.1498773628355641 -0.14631742465436365
    369.93951416015625 -0.24030318594034325 0.05851845831064248 2 0.6470800042152405 -0.24762932932586273
    369.94189453125 -0.16419311206883555 0.056503659093904084 2 1.30239999294281 -0.17439814012295055
    """

    private func read(_ text: String) -> [SpectrumChoice] {
        SpectrumFile.read(data: Data(text.utf8), url: URL(fileURLWithPath: "/tmp/product.ecsv"))
    }

    /// The normalized spectrum first — what the run was for — then the
    /// spectrum as read and its continuum, each with its own unit and σ;
    /// the medium the meta says.
    func testANormalizedProductOpensAsItsSpectra() throws {
        let choices = read(Self.normalized)
        XCTAssertEqual(choices.map(\.name), ["Normalized", "Spectrum", "Continuum"])
        let normalized = try XCTUnwrap(choices.first?.spectrum)
        XCTAssertEqual(normalized.segments[0].flux, [1.0, 0.5, 1.1])
        XCTAssertEqual(normalized.segments[0].uncertainty, [0.05, 0.05, 0.05])
        XCTAssertEqual(normalized.fluxUnit.label, "normalized")
        XCTAssertEqual(normalized.spectralUnit, .nanometres)
        XCTAssertEqual(normalized.medium, .air)
        XCTAssertEqual(normalized.observation.object, "HD 12345")
        XCTAssertEqual(normalized.observation.dateObs, "2007-07-12T06:16:42.248", "a value with colons in it")
        let spectrum = choices[1].spectrum
        XCTAssertEqual(spectrum.segments[0].flux, [2.0, 1.0, 2.2])
        XCTAssertEqual(spectrum.fluxUnit, .jansky)
        XCTAssertEqual(spectrum.segments[0].uncertainty, [0.1, 0.1, 0.1])
        XCTAssertEqual(choices[2].spectrum.segments[0].flux, [2.0, 2.0, 2.0])
        XCTAssertNil(choices[2].spectrum.segments[0].uncertainty)
    }

    /// The stack first, with its σ, then each epoch as resampled.
    func testAStackOpensAsTheStackThenEachEpoch() throws {
        let choices = read(Self.stack)
        XCTAssertEqual(choices.map(\.name), ["Stack", "Epoch 1", "Epoch 2"])
        XCTAssertEqual(choices[0].spectrum.segments[0].uncertainty?.first ?? 0, 0.05566422801798492, accuracy: 1e-15)
        XCTAssertEqual(choices[2].spectrum.segments[0].flux.first ?? 0, -0.14631742465436365, accuracy: 1e-15)
        XCTAssertNil(choices[1].spectrum.segments[0].uncertainty)
    }

    /// The run that made it, said with the spectrum: which analysis, which
    /// run, from which sources.
    func testAProductSaysTheRunThatMadeIt() throws {
        let stack = try XCTUnwrap(read(Self.stack).first?.spectrum.provenance.run)
        XCTAssertEqual(stack.analysis, "spec_stack_epochs")
        XCTAssertEqual(stack.title, "Stack epochs")
        XCTAssertEqual(stack.run, "20261110-020504-c1ef")
        XCTAssertEqual(stack.sources, ["1525350i.fits", "1573200i.fits"])
        let normalized = try XCTUnwrap(read(Self.normalized).last?.spectrum.provenance.run)
        XCTAssertEqual(normalized.sources, ["hd12345.fits"])
        XCTAssertEqual(normalized.title, "Normalize continuum")
    }

    /// What a source is — its object, where and by what it was observed,
    /// the frame its axis is in, a radio line's rest — written into a
    /// table's meta as a run's input carries it, is read back as it was:
    /// what a product carries of its sources opens as they did.
    func testASourcesDescriptionIsReadBackAsItWas() throws {
        var o = Spectrum1D.Observation()
        o.object = "16293-2422"
        o.telescope = "JCMT"
        o.instrument = "RxA3"
        o.program = "M07AU22"
        o.dateObs = "2007-07-12T06:16:42.248"
        o.resolvingPower = 65000
        o.temperatureScale = "TA*"
        o.restFrequency = 219.5603568e9
        o.velocityConvention = .radio
        o.sourceFrame = "LSRK"
        o.line = "C-18-O 2 - 1"
        o.frameCorrection = .init(frame: "barycentric", velocity: 18457.0)
        // Where it is on the sky: what an LSRK axis needs (live, 2026-11-14: a baseline's product
        // offered barycentric axes only).
        o.rightAscension = 248.0942
        o.declination = -24.4775
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: [219.45, 219.46, 219.47], flux: [0.1, 3.0, 0.2]))
        let spectrum = try XCTUnwrap(Spectrum1D(spectralUnit: .gigahertz, fluxUnit: .relative, medium: .vacuum,
                                                segments: [segment], observation: o,
                                                provenance: .init(reader: "test", hdu: nil, detail: "")))
        let text = SpectrumTable.text(spectrum, over: nil, format: .ecsv, meta: o.described)
        let back = try XCTUnwrap(read(text).first?.spectrum.observation)
        XCTAssertEqual(back.object, o.object)
        XCTAssertEqual(back.telescope, o.telescope)
        XCTAssertEqual(back.instrument, o.instrument)
        XCTAssertEqual(back.program, o.program)
        XCTAssertEqual(back.dateObs, o.dateObs)
        XCTAssertEqual(back.resolvingPower, o.resolvingPower)
        XCTAssertEqual(back.temperatureScale, o.temperatureScale)
        XCTAssertEqual(back.restFrequency, o.restFrequency)
        XCTAssertEqual(back.velocityConvention, o.velocityConvention)
        XCTAssertEqual(back.sourceFrame, o.sourceFrame)
        XCTAssertEqual(back.line, o.line)
        XCTAssertEqual(back.frameCorrection, o.frameCorrection)
        XCTAssertEqual(back.rightAscension, o.rightAscension)
        XCTAssertEqual(back.declination, o.declination)
    }

    /// Plan 68 T6: a product of a spectrum not yet in a frame reads back its
    /// time and site with the rest, so it can be put in one as its source
    /// could — a Baseline product of a topocentric spectrum kept its
    /// barycentric and LSRK axes only so; without the site it cannot.
    func testAProductOfASpectrumAsObservedCanStillBePutInAFrame() throws {
        var o = Spectrum1D.Observation()
        o.object = "16293-2422"
        o.rightAscension = 248.0942
        o.declination = -24.4775
        o.mjd = 54293.26056
        o.exposure = 1800
        o.siteLatitude = 19.8228
        o.siteLongitude = -155.477
        o.siteElevation = 4092
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: [219.45, 219.46, 219.47], flux: [0.1, 3.0, 0.2]))
        let spectrum = try XCTUnwrap(Spectrum1D(spectralUnit: .gigahertz, fluxUnit: .relative, medium: .vacuum,
                                                segments: [segment], observation: o,
                                                provenance: .init(reader: "test", hdu: nil, detail: "")))
        XCTAssertTrue(o.canBeInAFrame, "the source can")
        let back = try XCTUnwrap(read(SpectrumTable.text(spectrum, over: nil, format: .ecsv, meta: o.described)).first?.spectrum.observation)
        XCTAssertEqual(back.mjd, o.mjd)
        XCTAssertEqual(back.exposure, o.exposure)
        XCTAssertEqual(back.siteLatitude, o.siteLatitude)
        XCTAssertEqual(back.siteLongitude, o.siteLongitude)
        XCTAssertEqual(back.siteElevation, o.siteElevation)
        XCTAssertNil(back.frameCorrection, "as observed")
        XCTAssertTrue(back.canBeInAFrame, "its product can, as it could")

        var siteless = o
        siteless.siteLatitude = nil
        siteless.siteLongitude = nil
        let lost = try XCTUnwrap(read(SpectrumTable.text(spectrum, over: nil, format: .ecsv, meta: siteless.described)).first?.spectrum.observation)
        XCTAssertFalse(lost.canBeInAFrame, "no observatory, no correction")
        XCTAssertEqual(o.described.map(\.0).filter { ["mjd", "exposure", "latitude", "longitude", "elevation"].contains($0) },
                       ["mjd", "exposure", "latitude", "longitude", "elevation"], "after date_obs, once each")
    }

    /// A table no run made is read as before: one spectrum, no run; the
    /// columns' descriptions in the header are never taken for its meta.
    func testATableNoRunMadeIsReadAsBefore() throws {
        let text = """
        # %ECSV 1.0
        # ---
        # datatype:
        # - {name: wavelength, unit: nm, datatype: float64}
        # - {name: flux, unit: Jy, datatype: float64}
        # meta:
        #   object: HD 12345
        # schema: astropy-2.0
        wavelength flux
        500.0 2.0
        500.1 1.0
        """
        let choices = read(text)
        XCTAssertEqual(choices.count, 1)
        XCTAssertNil(choices[0].spectrum.provenance.run)
        XCTAssertNil(TextSpectrumReader.table(Self.normalized)?.meta["name"], "a column's description is no meta")
        XCTAssertEqual(choices[0].spectrum.observation.object, "HD 12345")
    }
}
