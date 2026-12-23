// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// What `set_spec_view` and its twin change, and how their words are read.
extension AppState {
    /// Applies `args` to `screen`, all or nothing (plan 59 3.6, Q8): every
    /// argument is checked against the state it would meet — the source it
    /// selects, that source's units — and only then does anything change, one
    /// argument group after another. Why not, when a value is not one it has.
    func applyView(_ args: SpecViewerTools.SetArgs, on screen: WorkspaceScreen, more: ScreenChange) -> ToolFailureReason? {
        let model = screen.workspace
        var changes: [@MainActor () -> Void] = []

        switch Self.screenChanges(args, on: model) {
        case .failure(let refused): return refused
        case .success(let made): changes = more.apply + made
        }
        // The source the rest meets: the one named, else the one selected.
        var target = model.selected
        if let key = args.source {
            let found: (id: UUID, title: String, kind: SourceKind)
            do throws(ToolFailureReason) { found = try model.source(named: key) } catch { return error }
            target = model.sources.first { $0.id == found.id }
            changes.append { model.selectedID = found.id }
        }
        guard let source = target else {
            if args.choice != nil || hasSpecViewChange(args) {
                if args.source == nil, model.selectedImage == nil, model.selectedPhotometry == nil { return .notOpen(screen.nothingOpen) }
                return .invalidArgument("Those change a spectrum, and an image or photometry table is selected: name a spectrum in `source`")
            }
            changes.forEach { $0() }
            return nil
        }
        // What the units are checked against: the spectrum asked for, when one is.
        var spectrum = source.spectrum
        var chosen = source.chosen
        if let key = args.choice {
            guard let choice = Self.choice(key, in: source) else {
                return .invalidArgument("No spectrum “\(key)”: \(source.choices.map(\.name).joined(separator: ", "))")
            }
            chosen = choice
            spectrum = source.choices.first { $0.id == choice }?.spectrum ?? spectrum
            changes.append { model.choose(choice, of: source.id) }
        }
        if let text = args.spectralUnit {
            if Self.isFile(text) { changes.append { model.setSpectralUnit(nil) } } else if let velocity = Self.velocityWords(text) {
                // A velocity axis, by its words (plan 64): of those the spectrum offers.
                // As the menu offers them for the source shown, a marked line's too; another's from its file.
                var offered = spectrum.map { SpectralUnit.velocityChoices(for: $0) } ?? []
                if source.id == model.selected?.id {
                    if chosen == source.chosen { offered = model.velocityChoices }
                    else if let line = model.display.velocityLine, let spectrum {
                        offered += SpectralUnit.velocityChoices(for: spectrum, line: (name: line.name, metres: line.metres))
                    }
                }
                guard let unit = offered.first(where: { velocity.matches($0) }) else {
                    return .invalidArgument(offered.isEmpty ? "\(source.title) offers no velocity axis: its file names no rest, or its wavelengths are in air"
                        : "No velocity axis “\(text)”: \(SpecViewSnapshot.velocityNames(offered).joined(separator: ", "))")
                }
                changes.append { model.setSpectralUnit(unit) }
            } else {
                guard let unit = Self.spectralUnit(named: text) else {
                    return .invalidArgument("“\(text)” is no spectral unit: one of \(SpectralUnit.all.map(\.label).joined(separator: ", ")), a velocity axis (\(model.names.viewTool)'s velocityAxes), or \"file\"")
                }
                changes.append { model.setSpectralUnit(unit) }
            }
        }
        // A velocity axis from a line mark (plan 65), where the unit is set: a range in the
        // same call is on it (seen live: it was taken in nm). The marks are known once the
        // source is; one not found puts everything back, below.
        var velocityRefused: String?
        if let key = args.velocityFrom {
            guard args.spectralUnit == nil else { return .invalidArgument("velocityFrom and spectralUnit each choose the axis: give one") }
            changes.append { [screenMarks = marks(of: screen)] in
                let lines = screenMarks.list.all.filter { $0.kind == .line }
                let wanted = key.trimmingCharacters(in: .whitespaces)
                if let mark = lines.first(where: { $0.id == wanted }) ?? lines.first(where: { $0.text.caseInsensitiveCompare(wanted) == .orderedSame }),
                   model.useVelocity(from: mark) { return }
                let names = lines.map { $0.text.isEmpty ? $0.id : "\($0.text) (\($0.id))" }
                velocityRefused = names.isEmpty ? "\(source.title) has no line mark: mark the line first (\(model.names.markTool))"
                    : "No line mark “\(key)” on \(source.title): \(names.joined(separator: ", "))"
            }
        }
        if let text = args.fluxUnit {
            if Self.isFile(text) { changes.append { model.setFluxUnit(nil) } } else {
                let choices = SpecDisplay.fluxUnitChoices(of: spectrum)
                guard let unit = choices.first(where: { $0.label == text }) ?? FluxUnit.parse(text).flatMap({ parsed in choices.first { $0 == parsed } })
                else { return .invalidArgument("“\(text)” is not a unit this flux converts to: \(choices.map(\.label).joined(separator: ", "))") }
                changes.append { model.setFluxUnit(unit == choices.first ? nil : unit) }
            }
        }
        if args.fit == true { changes.append { model.fit() } }
        if let range = args.range {
            guard let r = Self.range(range) else { return .invalidArgument("range is [low, high], low below high") }
            changes.append { model.show(r) }
        }
        if args.autoFlux == true { changes.append { model.display.yRange = nil } }
        if let range = args.fluxRange {
            guard let r = Self.range(range) else { return .invalidArgument("fluxRange is [low, high], low below high") }
            changes.append { model.display.yRange = r }
        }
        if args.clearBand == true { changes.append { model.display.band = nil } }
        if let band = args.band {
            guard let r = Self.range(band) else { return .invalidArgument("band is [low, high], low below high") }
            changes.append { model.display.band = r }
        }
        if let show = args.showUncertainty { changes.append { model.display.showUncertainty = show } }
        if let id = args.smooth {
            guard let smoothing = SpectrumSmoothing(id: id) else {
                return .invalidArgument("smooth is one of \(SpectrumSmoothing.offered.map(\.id).joined(separator: ", "))")
            }
            changes.append { model.setSmoothing(smoothing) }
        }
        switch args.zoom {
        case nil: break
        case "in": changes.append { model.zoomIn() }
        case "out": changes.append { model.zoomOut() }
        default: return .invalidArgument("zoom is in or out")
        }
        // Every argument holds: apply them, in order. A mark to step to is only
        // known once the source and the filter are what they will be; none, and
        // all is put back as it was.
        let before = (selected: model.selectedID, display: model.display, tool: model.plotTool, chosen: source.chosen)
        changes.forEach { $0() }
        func putBack() {
            model.selectedID = before.selected
            if args.choice != nil { model.choose(before.chosen, of: source.id) }
            model.display = before.display
            model.plotTool = before.tool
            more.putBack()
            model.refreshPlot()
        }
        if let refused = velocityRefused {
            putBack()
            return .invalidArgument(refused)
        }
        if let step = args.stepMark, marks(of: screen).step(forward: step == "next") == nil {
            putBack()
            return .invalidArgument(model.display.markFilter.isActive || args.markFilter != nil ? "No mark on \(source.title) matches the filter" : "\(source.title) has no marks")
        }
        return nil
    }

    /// The changes that need no source: the plot's tool, the marks looked for, the line lists.
    private static func screenChanges(_ args: SpecViewerTools.SetArgs, on model: SpecViewerModel)
        -> Result<[@MainActor () -> Void], ToolFailureReason> {
        var changes: [@MainActor () -> Void] = []

        if let text = args.tool {
            guard let tool = SpecPlotTool(rawValue: text) else { return .failure(.invalidArgument("tool is move, band or line")) }
            changes.append { model.plotTool = tool }
        }
        if args.clearMarkFilter == true { changes.append { model.display.markFilter = SpecMarkFilter() } }
        if let f = args.markFilter {
            let filter: SpecMarkFilter
            switch Self.markFilter(text: f.text, kind: f.kind, author: f.author, argument: "markFilter.") {
            case .success(let made): filter = made
            case .failure(let refused): return .failure(refused)
            }
            changes.append { model.display.markFilter = filter }
        }
        if let lists = args.lineLists {
            let unknown = lists.filter { SpectralLineLists.list(id: $0) == nil }
            guard unknown.isEmpty else {
                return .failure(.invalidArgument("No line list \(unknown.joined(separator: ", ")): \(SpectralLineLists.all.map(\.id).joined(separator: ", "))"))
            }
            changes.append { model.display.lineLists = lists }
        }
        if let z = args.redshift {
            guard z.isFinite, (-0.5...15).contains(z) else { return .failure(.invalidArgument("redshift is from -0.5 to 15")) }
            changes.append { model.display.redshift = z }
        }
        switch args.lineMedium {
        case nil: break
        case "air": changes.append { model.display.lineMedium = .air }
        case "vacuum": changes.append { model.display.lineMedium = .vacuum }
        case "file": changes.append { model.display.lineMedium = nil }
        default: return .failure(.invalidArgument("lineMedium is air, vacuum or file"))
        }
        if let step = args.stepMark, step != "next", step != "previous" { return .failure(.invalidArgument("stepMark is next or previous")) }

        return .success(changes)
    }

    /// A velocity axis named by its words — "km/s radio LSRK", or a velocity
    /// unit's id — what each word asks of it; nil for any other unit.
    struct VelocityWords {
        let id: String?
        let words: Set<String>

        func matches(_ unit: SpectralUnit) -> Bool {
            guard let v = unit.velocity else { return false }
            if let id { return unit.id == id }
            let known: Set<String> = [v.convention.rawValue, v.frame.lowercased()]
            return words.isSubset(of: known)
        }
    }

    static func velocityWords(_ text: String) -> VelocityWords? {
        if SpectralUnit.unit(withID: text)?.velocity != nil { return VelocityWords(id: text, words: []) }
        let lower = text.lowercased()
        guard lower.contains("km/s") || lower.contains("velocity") else { return nil }
        let words = lower.split(whereSeparator: { " ,;·—-".contains($0) }).map(String.init)
            .filter { !["km/s", "velocity", "in", "the"].contains($0) }
        return VelocityWords(id: nil, words: Set(words))
    }

    /// Whether `a` changes something only a spectrum has.
    private func hasSpecViewChange(_ a: SpecViewerTools.SetArgs) -> Bool {
        [a.spectralUnit, a.fluxUnit, a.zoom, a.stepMark, a.velocityFrom, a.smooth].contains { $0 != nil } || [a.range, a.fluxRange, a.band].contains { $0 != nil }
            || [a.fit, a.autoFlux, a.clearBand, a.showUncertainty].contains { $0 != nil }
    }

    // MARK: - Naming things

    static func choice(_ key: String, in source: SpecSource) -> String? {
        source.choices.first { $0.id == key }?.id
            ?? source.choices.first { $0.name.caseInsensitiveCompare(key) == .orderedSame }?.id
    }

    private static func isFile(_ text: String) -> Bool { ["file", "own", "as the file"].contains(text.lowercased()) }

    nonisolated static func range(_ values: [Double]) -> ClosedRange<Double>? {
        guard values.count == 2, values.allSatisfy(\.isFinite), values[0] < values[1] else { return nil }
        return values[0]...values[1]
    }

    /// A spectral unit by its label or a file's spelling of it; no velocity.
    static func spectralUnit(named text: String) -> SpectralUnit? {
        SpectralUnit.all.first { $0.label == text } ?? SpectralUnit.parse(text)
    }

    /// The marks looked for, from a tool's words; `argument` is what their names start with.
    static func markFilter(text: String?, kind: String?, author: String?, argument: String = "")
        -> Result<SpecMarkFilter, ToolFailureReason> {
        var filter = SpecMarkFilter()
        filter.text = text ?? ""
        guard let kind = SpecMarkFilter.Kind(rawValue: kind ?? "all") else {
            return .failure(.invalidArgument("\(argument)kind is all, lines, bands or labels"))
        }
        guard let author = SpecMarkFilter.Author(rawValue: author ?? "anyone") else {
            return .failure(.invalidArgument("\(argument)author is anyone, mine or assistant"))
        }
        filter.kind = kind
        filter.author = author
        return .success(filter)
    }
}
