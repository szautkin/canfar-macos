// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// What a drag on the plot does (plan 55 tier 1.4): the tools are in
/// sight, so nobody has to know ⌘-drag or the right-click.
enum SpecPlotTool: String, CaseIterable, Sendable { case move, band, line }

/// What a spectrum chart needs of whoever shows one (plan 69): how the
/// spectrum is shown, what a drag does, the spectrum selected, and a way
/// to have it prepared again. The plot, its overview and its toolbar take
/// this and values — never a tile's model, never an analysis — so Spec
/// Viewer and Remote Analysis show the one chart.
///
/// The axis and the view — the units shown, the zoom, the pan — follow
/// from these alone, below, the same for every chart.
@MainActor
protocol SpectrumChartModel: AnyObject, Observable {
    /// How the selected spectrum is shown: a display choice only.
    var display: SpecDisplay { get set }
    /// What a drag on the plot does.
    var plotTool: SpecPlotTool { get set }
    /// The spectrum selected, as read; nil with none.
    var selectedSpectrum: Spectrum1D? { get }
    /// Prepares the selected spectrum again in the display's units: called
    /// when a unit or the smoothing changes.
    func refreshPlot()
}

extension SpectrumChartModel {
    // MARK: - The axis

    /// The units the selected spectrum is shown in.
    var shownSpectralUnit: SpectralUnit? { display.spectralUnit ?? selectedSpectrum?.spectralUnit }
    /// The flux unit chosen, when the selected spectrum converts to it, else
    /// its own: a choice made for one source (mJy for an HST spectrum) does
    /// not strand another it cannot apply to (a normalized one).
    var shownFluxUnit: FluxUnit? {
        guard let own = selectedSpectrum?.fluxUnit else { return nil }
        if let chosen = display.fluxUnit, own.converts(to: chosen) { return chosen }
        return own
    }

    /// The whole spectral axis in the shown unit — from the spectrum, not
    /// the prepared plot, which lags a unit change while it is made again.
    var shownFullRange: ClosedRange<Double>? {
        guard let spectrum = selectedSpectrum, let range = spectrum.spectralRange, let unit = shownSpectralUnit else { return nil }
        return SpectralUnit.convert(range, from: spectrum.spectralUnit, to: unit)
    }

    /// Flux units the selected spectrum can be shown in: its own, and the
    /// ones it converts to.
    var fluxUnitChoices: [FluxUnit] { SpecDisplay.fluxUnitChoices(of: selectedSpectrum) }

    /// The velocity axes the selected spectrum can be shown on (plan 64):
    /// from the rest its file names, in its convention and frames.
    var velocityChoices: [SpectralUnit] {
        guard let spectrum = selectedSpectrum else { return [] }
        let fromLine = display.velocityLine.map {
            SpectralUnit.velocityChoices(for: spectrum, line: (name: $0.name, metres: $0.metres))
        } ?? []
        return SpectralUnit.velocityChoices(for: spectrum) + fromLine
    }

    /// Shows the axis as velocities from `mark`, a line the person marked
    /// (plan 65): its place is the rest, in the spectrum's own medium. False
    /// for a mark that is no line on a spectrum.
    @discardableResult
    func useVelocity(from mark: Mark) -> Bool {
        guard mark.kind == .line, mark.anchor.space == .spectral, mark.anchor.x > 0, let spectrum = selectedSpectrum else { return false }
        let name = mark.text.isEmpty ? String(localized: "the marked line") : mark.text
        guard let unit = SpectralUnit.velocityChoices(for: spectrum, line: (name: name, metres: mark.anchor.x)).first else { return false }
        display.velocityLine = SpecDisplay.VelocityLine(name: name, metres: mark.anchor.x)
        setSpectralUnit(unit)
        return true
    }

    /// The lines of the lists shown, where they fall in `unit` — the plot's,
    /// which a unit just chosen reaches a moment later (plan 55 tier 1.2).
    func lineOverlay(in unit: SpectralUnit) -> SpecLineOverlay {
        guard !display.lineLists.isEmpty else { return .none }
        let medium = SpecLineOverlay.medium(chosen: display.lineMedium, file: selectedSpectrum?.medium)
        return .make(lists: display.lineLists, redshift: display.redshift, medium: medium, unit: unit)
    }

    /// Shows the spectral axis in `unit` (nil: the spectrum's own), keeping
    /// what is in view: the range and the band move with the unit.
    func setSpectralUnit(_ unit: SpectralUnit?) {
        guard unit != display.spectralUnit, let from = shownSpectralUnit else { return }
        let to = unit ?? selectedSpectrum?.spectralUnit ?? from
        display.xRange = display.xRange.flatMap { SpectralUnit.convert($0, from: from, to: to) }
        display.band = display.band.flatMap { SpectralUnit.convert($0, from: from, to: to) }
        display.spectralUnit = unit
        refreshPlot()
    }

    /// Smooths what the plot draws (plan 66 P3), off the main actor: the
    /// last choice wins. The spectrum, runs and exports stay as read.
    func setSmoothing(_ smoothing: SpectrumSmoothing) {
        guard smoothing != display.smoothing else { return }
        display.smoothing = smoothing
        refreshPlot()
    }

    /// Shows the flux in `unit` (nil: the spectrum's own); the flux range starts afresh.
    func setFluxUnit(_ unit: FluxUnit?) {
        guard unit != display.fluxUnit else { return }
        display.fluxUnit = unit
        display.yRange = nil
        refreshPlot()
    }

    // MARK: - The view

    /// Each press of Zoom In or Zoom Out, ⌘+ or ⌘−.
    static var zoomStep: Double { 1.5 }

    /// Zooms around the middle of what is in view.
    func zoomIn() { zoomAroundMiddle(by: 1 / Self.zoomStep) }
    func zoomOut() { zoomAroundMiddle(by: Self.zoomStep) }
    /// Zoomed in: there is more to show.
    var canZoomOut: Bool { display.xRange != nil }

    private func zoomAroundMiddle(by factor: Double) {
        guard let range = display.xRange ?? shownFullRange else { return }
        zoom(by: factor, around: (range.lowerBound + range.upperBound) / 2)
    }

    /// The whole spectrum, its flux range chosen afresh.
    func fit() {
        display.xRange = nil
        display.yRange = nil
    }

    /// Zooms the spectral axis by `factor` (below 1 is in) around `x`.
    func zoom(by factor: Double, around x: Double) {
        guard x.isFinite, let full = shownFullRange else { return }
        let range = display.xRange ?? full
        let span = (range.upperBound - range.lowerBound) * factor
        let minimum = (full.upperBound - full.lowerBound) * 1e-6
        guard span > minimum else { return }
        if span >= full.upperBound - full.lowerBound { display.xRange = nil; return }
        let share = (x - range.lowerBound) / (range.upperBound - range.lowerBound)
        let low = x - share * span
        display.xRange = Self.clamped(low...(low + span), within: full)
    }

    /// Zooms the flux axis by `factor` (below 1 is in) around `y`, from
    /// `shown` — the range on screen, which is the automatic one until the
    /// person sets their own.
    func zoomFlux(by factor: Double, around y: Double, shown: ClosedRange<Double>) {
        let span = (shown.upperBound - shown.lowerBound) * factor
        guard span.isFinite, span > 0 else { return }
        let share = (y - shown.lowerBound) / (shown.upperBound - shown.lowerBound)
        let low = y - share * span
        // Zoomed far in, the span is lost in the numbers' last digit: a range with no height draws nothing.
        guard low.isFinite, (low + span).isFinite, low + span > low else { return }
        display.yRange = low...(low + span)
    }

    /// Moves the view along the spectral axis by `fraction` of what is in view.
    func pan(by fraction: Double) {
        guard let full = shownFullRange, let range = display.xRange else { return }
        let shift = (range.upperBound - range.lowerBound) * fraction
        guard shift.isFinite else { return }
        display.xRange = Self.clamped((range.lowerBound + shift)...(range.upperBound + shift), within: full)
    }

    /// Shows `range` of the spectral axis; nil or all of it is the whole.
    func show(_ range: ClosedRange<Double>?) {
        guard let full = shownFullRange, let range else { display.xRange = nil; return }
        display.xRange = range.lowerBound <= full.lowerBound && range.upperBound >= full.upperBound
            ? nil : Self.clamped(range, within: full)
    }

    /// Centres the view on a place given as a wavelength in metres (a
    /// mark), keeping the span shown; the whole spectrum stays the whole.
    func centre(onMetres metres: Double) {
        guard let unit = shownSpectralUnit, let x = unit.value(fromMetres: metres), let range = display.xRange else { return }
        let half = (range.upperBound - range.lowerBound) / 2
        show((x - half)...(x + half))
    }

    private static func clamped(_ range: ClosedRange<Double>, within full: ClosedRange<Double>) -> ClosedRange<Double> {
        let span = min(range.upperBound - range.lowerBound, full.upperBound - full.lowerBound)
        let low = min(max(range.lowerBound, full.lowerBound), full.upperBound - span)
        return low...(low + span)
    }
}

extension SpectralUnit {
    /// The stretch `range` (in `from`) is in `to`, low end first; nil when an end is no place there.
    static func convert(_ range: ClosedRange<Double>, from: SpectralUnit, to: SpectralUnit) -> ClosedRange<Double>? {
        guard let a = convert(range.lowerBound, from: from, to: to),
              let b = convert(range.upperBound, from: from, to: to) else { return nil }
        return min(a, b)...max(a, b)
    }
}
