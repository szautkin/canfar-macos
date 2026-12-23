// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore

/// Runs' values as tables (plan 55 2.9.3). One run: a row per value — its
/// name (`centre_1`), value, σ and unit — tab-separated for Copy Values (a
/// spreadsheet pastes it), or CSV, or ECSV with the run's provenance in its
/// header. Several runs: a row per run, side by side, to compare lines or
/// epochs. Names are the run's own, as `get_analysis_run` and the run as
/// Python name them.
public enum AnalysisResultTable {
    public enum Format: String, CaseIterable, Codable, Sendable {
        /// Tab-separated, for the clipboard.
        case tsv
        case csv
        case ecsv

        public var fileExtension: String { rawValue }
    }

    /// The values `descriptor` declares that `run` gave, a component's in
    /// order: `centre_1`, `fwhm_1`, …, `centre_2`, …, `chi2r`.
    public static func keys(_ run: AnalysisRun, _ descriptor: AnalysisDescriptor) -> [String] {
        keys(Set(run.envelope.values.keys), descriptor)
    }

    static func keys(_ present: Set<String>, _ descriptor: AnalysisDescriptor) -> [String] {
        let values = descriptor.outputs.filter { if case .value = $0.kind { true } else { false } }
        var keys: [String] = []
        let components = present.compactMap { key -> Int? in
            values.contains { $0.perComponent && key.hasPrefix($0.name + "_") } ? Int(key.split(separator: "_").last ?? "") : nil
        }
        for index in Set(components).sorted() {
            keys += values.filter(\.perComponent).map { "\($0.name)_\(index)" }.filter(present.contains)
        }
        keys += values.filter { !$0.perComponent && present.contains($0.name) }.map(\.name)
        return keys
    }

    // MARK: - One run

    /// `run`'s values as `format`: name, value, σ, unit.
    public static func values(_ run: AnalysisRun, _ descriptor: AnalysisDescriptor, format: Format) -> String {
        let rows = keys(run, descriptor).compactMap { key in run.envelope.values[key].map { (key, $0) } }
        var out = ""
        switch format {
        case .tsv, .csv:
            out = row(["name", "value", "sigma", "unit"], format) + "\n"
        case .ecsv:
            out = "# %ECSV 1.0\n# ---\n# datatype:\n"
            out += "# - {name: name, datatype: string}\n# - {name: value, datatype: float64}\n"
            out += "# - {name: sigma, datatype: float64}\n# - {name: unit, datatype: string}\n"
            out += meta(run, descriptor)
            out += "# schema: astropy-2.0\nname value sigma unit\n"
        }
        for (key, measured) in rows {
            out += row([key, number(measured.value), measured.sigma.map(number) ?? (format == .ecsv ? "nan" : ""),
                        measured.unit ?? ""], format) + "\n"
        }
        return out
    }

    // MARK: - Several runs

    /// `runs` of `descriptor`, one row each, oldest first: the run, when it
    /// finished, its sources and band, every parameter, then each value with
    /// its σ and unit.
    public static func runs(_ runs: [AnalysisRun], _ descriptor: AnalysisDescriptor, format: Format) -> String {
        let ordered = runs.filter { $0.analysis == descriptor.id }.sorted { $0.finishedAt < $1.finishedAt }
        let valueKeys = keys(Set(ordered.flatMap { $0.envelope.values.keys }), descriptor)
        let parameters = descriptor.parameters.map(\.name)
        let fixed = ["run", "finished", "sources", "band_lower", "band_upper", "band_unit"]
        // The unit its spectral parameters are in, after them: a band's, or a run's with none (plan 68 T1).
        let spectral = descriptor.parameters.contains(where: \.isSpectral) ? ["parameters_unit"] : []
        // Each column with its type. A parameter named as another column is `parameter_<name>`:
        // a table has each name once.
        let values = valueKeys.flatMap { [($0, "float64"), ("\($0)_sigma", "float64"), ("\($0)_unit", "string")] }
        let taken = Set(fixed + spectral + values.map(\.0))
        let columns = fixed.map { ($0, ["band_lower", "band_upper"].contains($0) ? "float64" : "string") }
            + parameters.map { (taken.contains($0) ? "parameter_\($0)" : $0, "string") }
            + spectral.map { ($0, "string") } + values
        let names = columns.map(\.0)
        var out = ""
        switch format {
        case .tsv, .csv:
            out = row(names, format) + "\n"
        case .ecsv:
            out = "# %ECSV 1.0\n# ---\n# datatype:\n"
            for (name, datatype) in columns {
                out += "# - {name: \(name), datatype: \(datatype)}\n"
            }
            out += "# meta:\n#   analysis: \(SpectrumTable.yaml(descriptor.id))\n#   title: \(SpectrumTable.yaml(descriptor.title))\n"
            out += "# schema: astropy-2.0\n" + names.joined(separator: " ") + "\n"
        }
        let missing = format == .ecsv ? "nan" : ""
        for run in ordered {
            var cells = [run.id, date(run.finishedAt), run.inputs.map(\.name).joined(separator: "; "),
                         run.band.map { number($0.lower) } ?? missing, run.band.map { number($0.upper) } ?? missing,
                         run.band?.unit ?? ""]
            cells += parameters.map { run.parameters[$0].map(text) ?? "" }
            if !spectral.isEmpty { cells.append(run.spectralParametersUnit ?? "") }
            for key in valueKeys {
                let measured = run.envelope.values[key]
                cells += [measured.map { number($0.value) } ?? missing, measured?.sigma.map(number) ?? missing, measured?.unit ?? ""]
            }
            out += row(cells, format) + "\n"
        }
        return out
    }

    // MARK: - Writing

    /// The run's provenance, as an ECSV header's meta.
    static func meta(_ run: AnalysisRun, _ descriptor: AnalysisDescriptor) -> String {
        var pairs: [(String, String)] = [
            ("analysis", run.analysis), ("title", descriptor.title), ("version", run.version), ("run", run.id),
            ("engine", run.engine.rawValue), ("finished", date(run.finishedAt)),
            ("sources", run.inputs.map(\.name).joined(separator: "; ")),
        ]
        if let band = run.band { pairs.append(("band", "\(number(band.lower)) \(number(band.upper)) \(band.unit)")) }
        for name in descriptor.parameters.map(\.name) {
            if let value = run.parameters[name] { pairs.append(("parameter_\(name)", text(value))) }
        }
        // A run with no band says the unit its spectral parameters are in (plan 68 T1).
        if let unit = run.parametersUnit { pairs.append(("parameters_unit", unit)) }
        for (name, version) in run.envelope.env.sorted(by: { $0.key < $1.key }) { pairs.append(("env_\(name)", version)) }
        return "# meta:\n" + pairs.map { "#   \($0.0): \(SpectrumTable.yaml($0.1))\n" }.joined()
    }

    static func row(_ cells: [String], _ format: Format) -> String {
        switch format {
        case .tsv: cells.map { oneLine($0).replacingOccurrences(of: "\t", with: " ") }.joined(separator: "\t")
        case .csv: cells.map { quoted($0, when: ",\"\r\n") }.joined(separator: ",")
        // astropy reads ECSV a line at a time, and a line starting with # as a comment.
        case .ecsv: cells.map(oneLine).map { $0.isEmpty ? "\"\"" : quoted($0, when: " \"\t", orStarting: "#") }
            .joined(separator: " ")
        }
    }

    private static func oneLine(_ cell: String) -> String {
        cell.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }

    /// Scalar by scalar: "\r\n" is one `Character`, equal to neither of its two.
    private static func quoted(_ cell: String, when special: String, orStarting lead: String? = nil) -> String {
        let specials = special.unicodeScalars
        guard cell.unicodeScalars.contains(where: { specials.contains($0) }) || lead.map(cell.hasPrefix) == true else { return cell }
        return "\"" + cell.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func number(_ value: Double) -> String { SpectrumTable.number(value) }

    /// A parameter's value as a cell: numbers as written, a list by `;`.
    public static func text(_ value: JSONValue) -> String {
        switch value {
        case .null: ""
        case .bool(let flag): flag ? "true" : "false"
        case .int(let number): "\(number)"
        case .double(let number): self.number(number)
        case .string(let string): string
        // A list of windows keeps its pairs: "654.5..656;658..660".
        case .array(let items): items.map { item in
            if case .array(let ends) = item { ends.map(text).joined(separator: "..") } else { text(item) }
        }.joined(separator: ";")
        case .object: AnalysisPython.literal(value)
        }
    }

    static func date(_ date: Date) -> String {
        AnalysisDates.shared.string(from: date, fractional: false)
    }
}
