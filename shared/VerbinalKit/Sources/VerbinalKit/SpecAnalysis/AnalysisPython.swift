// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore

/// A CANFAR run as Python (plan 55 2.9, D19–D20): the recipe's function on
/// arrays, called on the spectrum the run measured with the values it ran
/// with — each written out, its seed included, so it gives the same numbers
/// — then what it found, named as the run named it. It is the person's own
/// code: Verbinal's recipe is not changed by it (D19).
public enum AnalysisPython {
    /// Where the run's input is.
    public enum Input: Sendable, Equatable {
        /// In the run's folder of a project in the person's storage, from
        /// their home (`Verbinal-Analysis/HD 12345`): `runs/<id>/inputs/0.ecsv`.
        case kept(project: String)
        /// Not kept on CANFAR (a project on this Mac): the script names a
        /// file for the person to give it.
        case notKept
    }

    /// The script for `run` of `descriptor`, with Verbinal's package at
    /// `package` in the person's home (`.verbinal/analysis/1.0.0`); nil for
    /// an analysis that is not a CANFAR recipe on spectra. A recipe of
    /// several spectra puts them in the first's units with its own
    /// `same_units(sources)`, then calls its function on the lists.
    public static func script(_ descriptor: AnalysisDescriptor, run: AnalysisRun, package: String, input: Input) -> String? {
        guard case .canfar(_, _, let calls) = descriptor.engine, descriptor.inputs.data == .spectrum else { return nil }
        let several = descriptor.inputs.count.upperBound > 1
        var lines = [
            "# \(comment(descriptor.title)) \(comment(run.version)), run \(comment(run.id)), from Verbinal.",
            several ? "# The recipe's own function on the spectra the run used, with the values"
                : "# The recipe's own function on the spectrum the run measured, with the values",
            "# it ran with, its seed included: it gives the run's numbers. Change any of",
            "# it freely: this copy is yours; Verbinal's recipe stays as it is.",
            "import os",
            "import sys",
            "",
        ]
        // Values in the unit the run was set up in — its band's, else the one its record says (plan 68
        // T1) — converted for the recipe, as the run converted them; none to convert in an empty list.
        let unit = run.spectralParametersUnit
        let spectral = descriptor.spectralParameters(givenIn: run.parameters)
        if !spectral.isEmpty, unit?.isEmpty == false { lines += ["import astropy.units as u", ""] }
        lines += [
            "sys.path.insert(0, os.path.expanduser(\(literal(.string("~/\(package)")))))",
            "from verbinal_analysis import inputs",
            "from verbinal_analysis.recipes import \(descriptor.id) as recipe",
            "",
        ]
        // Plain ASCII, as code is typed: Remote Compute's editor flags a typographic dash.
        let band = run.band.map { " (\(number($0.lower)) to \(number($0.upper)) \(comment($0.unit)))" } ?? ""
        switch input {
        case .kept(let project) where several:
            let tables = run.inputs.indices.map { "{\"table\": \(literal(.string("runs/\(run.id)/inputs/\($0).ecsv")))}" }
            lines += [
                "# The spectra the run used\(band), as Spec Viewer read them, in the first's units.",
                "folder = os.path.expanduser(\(literal(.string("~/\(project)"))))",
                "request = {\"inputs\": [\(tables.joined(separator: ", "))]}",
                "sources = [inputs.spectrum(request, folder, index) for index in range(\(run.inputs.count))]",
                "xs, ys, sigmas = recipe.same_units(sources)",
                "spectrum = sources[0]",
            ]
        case .notKept where several:
            lines += [
                "# The run's spectra are not in your CANFAR storage: export each\(band)",
                "# as ECSV from Spec Viewer, and list their paths here.",
                "request = {\"inputs\": [{\"table\": \"spectrum_1.ecsv\"}, {\"table\": \"spectrum_2.ecsv\"}]}",
                "sources = [inputs.spectrum(request, os.getcwd(), index) for index in range(len(request[\"inputs\"]))]",
                "xs, ys, sigmas = recipe.same_units(sources)",
                "spectrum = sources[0]",
            ]
        case .kept(let project):
            lines += [
                "# The spectrum the run measured, cut to its band\(band), as Spec Viewer read it.",
                "folder = os.path.expanduser(\(literal(.string("~/\(project)"))))",
                "spectrum = inputs.spectrum({\"inputs\": [{\"table\": \(literal(.string("runs/\(run.id)/inputs/0.ecsv")))}]}, folder)",
            ]
        case .notKept:
            lines += [
                "# The run's spectrum is not in your CANFAR storage: export its band\(band)",
                "# as ECSV from Spec Viewer, and put its path here.",
                "spectrum = inputs.spectrum({\"inputs\": [{\"table\": \"spectrum.ecsv\"}]}, os.getcwd())",
            ]
        }
        let arguments = several ? "    xs, ys, sigmas,"
            : descriptor.inputs.absoluteAxis ? "    *recipe.in_angstrom(spectrum)," : "    spectrum.x, spectrum.flux, spectrum.sigma,"
        lines += ["", "found = recipe.\(calls)(", arguments]
        for parameter in descriptor.parameters {
            guard let value = run.parameters[parameter.name] else { continue }
            if spectral.contains(where: { $0.name == parameter.name }), let unit, !unit.isEmpty {
                // The recipe's axis: Å when its function takes that, else the spectrum's own.
                let axis = descriptor.inputs.absoluteAxis && !several ? "u.AA" : "spectrum.x_unit"
                // In the unit the run was set up in; the recipe compares it with the data's. A list of
                // [from, to] windows converts whole: each one's ends in the data's unit.
                lines.append("    \(parameter.name)=u.Quantity(\(literal(value)), \(literal(.string(unit))))"
                             + ".to_value(\(axis), equivalencies=u.spectral()),")
            } else {
                lines.append("    \(parameter.name)=\(literal(value)),")
            }
        }
        if descriptor.inputs.observations {
            // One spectrum's script has no `sources`.
            let observations = several ? "[source.observation for source in sources]" : "[spectrum.observation]"
            lines.append("    observations=\(observations),  # each one's time, place and frame")
        }
        if descriptor.inputs.absoluteAxis {
            lines.append("    medium=spectrum.medium,  # air or vacuum, as the spectrum says")
        }
        lines += [
            "    seed=\(literal(.string(run.id))),  # its seed: any random draws, as the run drew them",
            ")",
            "",
            "for name, (value, sigma, unit) in recipe.measured(found, spectrum).items():",
            "    print(name, \"=\", value, \"\" if sigma is None else f\"+/- {sigma}\", unit or \"\")",
        ]
        return lines.joined(separator: "\n") + "\n"
    }

    /// `value` as a Python literal: JSON's strings are Python's.
    public static func literal(_ value: JSONValue) -> String {
        switch value {
        case .null: return "None"
        case .bool(let flag): return flag ? "True" : "False"
        case .int(let number): return "\(number)"
        case .double(let number): return number.isFinite ? number.description : "float(\"\(number)\")"
        case .string(let text): return quoted(text)
        case .array(let items): return "[" + items.map(literal).joined(separator: ", ") + "]"
        case .object(let fields):
            return "{" + fields.sorted { $0.key < $1.key }.map { literal(.string($0.key)) + ": " + literal($0.value) }
                .joined(separator: ", ") + "}"
        }
    }

    /// `text` in double quotes, escaped as JSON escapes it, which Python reads the same.
    private static func quoted(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case _ where scalar.value < 0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }

    /// A value from a run's record, fit for a comment: no line break ends the
    /// comment, and no `:` or `=` makes its first line an encoding line (PEP 263).
    private static func comment(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            CharacterSet.controlCharacters.contains(scalar) || CharacterSet.newlines.contains(scalar)
                || scalar == ":" || scalar == "=" ? " " : scalar
        }))
    }

    private static func number(_ value: Double) -> String { value.wholeText ?? value.description }
}
