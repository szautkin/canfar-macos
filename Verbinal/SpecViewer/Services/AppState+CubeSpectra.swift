// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// The Cube Viewer's spectra sent to Spec Viewer (plan 55 tier 1.5, Q6): the
/// spaxel the probe is on, or a circle's or a box's mean spectrum — each a
/// source of its own on the cube's spectral axis.
extension AppState {
    /// The cube's spectral axis, read as a spectrum's; why not when it is none.
    private func cubeSpectralAxis() -> Result<SpectralWCS, Problem> {
        guard cubeViewer.cube != nil else { return .failure(Problem(.refused, String(localized: "Open a cube first"), retry: false)) }
        guard let axis = cubeViewer.wcs?.spectral else {
            return .failure(Problem(.refused, String(localized: "The cube has no spectral axis"), retry: false))
        }
        return .success(axis)
    }

    /// Why `mark` has no region spectrum to send now; nil when it has.
    func cubeRegionProblem(_ mark: Mark) -> String? {
        guard mark.kind == .circle || mark.kind == .rect, mark.extent?.isValid == true else {
            return String(localized: "Only a circle or a box holds a region")
        }
        if case .failure(let problem) = cubeSpectralAxis() { return problem.message }
        guard !cubeViewer.isStreamed else {
            return String(localized: "This cube is too large to hold in memory: its region's spectrum would read the whole file")
        }
        return nil
    }

    /// The probe's spectrum — or, with `mark`, its circle's or box's mean
    /// spectrum — sent to Spec Viewer and shown there; why not, when it
    /// cannot be. With a project open, the person is asked first.
    func sendCubeSpectrumToSpecViewer(mark: Mark? = nil, asking: Bool = true) async -> String? {
        let cube = cubeViewer
        let axis: SpectralWCS
        switch cubeSpectralAxis() {
        case .success(let found): axis = found
        case .failure(let problem): return problem.message
        }
        guard let url = cube.fileURL, let model = cube.cube else { return String(localized: "Open a cube first") }
        var observation = Spectrum1D.Observation()
        observation.object = cube.fileName
        let values: [Float], id: String, name: String, what: String
        if let mark {
            if let why = cubeRegionProblem(mark) { return why }
            let extent = mark.extent ?? Mark.Extent(halfWidth: 0, halfHeight: 0)
            let region = CubeRegion(shape: mark.kind == .rect ? .box : .ellipse, centreX: mark.anchor.x, centreY: mark.anchor.y,
                                    halfWidth: extent.halfWidth, halfHeight: extent.halfHeight)
            guard let mean = await model.meanSpectrum(in: region) else {
                return String(localized: "The region holds no spaxel of the cube")
            }
            let label = mark.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let at = "(\(Int(mark.anchor.x.rounded())), \(Int(mark.anchor.y.rounded())))"
            let count = mean.spaxels, file = url.lastPathComponent
            values = mean.values
            id = "region-\(mark.id)"
            // Each shape's sentence whole: a word spliced in reads wrong in French.
            if !label.isEmpty {
                name = String(localized: "Mean of “\(label)”, \(count) spaxels")
            } else if mark.kind == .rect {
                name = String(localized: "Mean of the box at \(at), \(count) spaxels")
            } else {
                name = String(localized: "Mean of the circle at \(at), \(count) spaxels")
            }
            what = mark.kind == .rect ? String(localized: "the mean of \(count) spaxels in the box at \(at) of \(file)")
                : String(localized: "the mean of \(count) spaxels in the circle at \(at) of \(file)")
        } else {
            guard let probe = cube.probeSpectrum, let point = cube.probePoint else {
                return String(localized: "Probe a pixel first: its spectrum is what is sent")
            }
            values = probe
            id = "spaxel-\(point.x)-\(point.y)"
            name = String(localized: "Spaxel (\(point.x), \(point.y))")
            what = String(localized: "spaxel (\(point.x), \(point.y)) of \(url.lastPathComponent)")
        }
        guard let spectrum = Spectrum1D.fromCube(values, axis: axis, bunit: cube.bunit, what: what, observation: observation) else {
            return String(localized: "The cube's third axis (\(axis.ctype)) is no spectral axis")
        }
        let viewer = specViewer
        navigateTo(.specViewer)
        // Into an open project on the person's word (plan 67 4b decision 3); `asking` false: an assistant's call said so.
        if asking, projectSession.projects.open != nil, !viewer.sources.contains(where: { $0.url == url && $0.choices.contains { $0.id == id } }) {
            projectSession.askToAdd(name) { viewer.add(spectrum, id: id, name: name, from: url) }
            return nil
        }
        viewer.add(spectrum, id: id, name: name, from: url)
        return nil
    }

    /// What a cube mark's menu does, with the region's spectrum Spec Viewer takes.
    func cubeMarkCommands(_ model: CubeViewerModel, target: MarkStore.Target) -> CubeMarkCommands {
        var host = CubeMarkCommands(cube: model, editor: cubeMarkEditor, target: target, search: { [weak self] ra, dec in
            self?.dispatch(.searchCoordinates(ra: ra, dec: dec))
        })
        host.sendSpectrum = { [weak self] mark in
            Task { @MainActor in
                guard let self else { return }
                if let why = await self.sendCubeSpectrumToSpecViewer(mark: mark) { model.toast = why }
            }
        }
        host.spectrumProblem = { [weak self] mark in self?.cubeRegionProblem(mark) }
        return host
    }
}
