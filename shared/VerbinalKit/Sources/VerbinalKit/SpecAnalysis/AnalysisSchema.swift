// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore

/// What is generated from a descriptor: the tool's input schema and
/// description, and the manual's table of analyses. Nothing here is
/// written by hand per analysis, so a tool cannot say what its descriptor
/// does not.
public enum AnalysisSchema {

    // MARK: - The tool's input schema

    /// The band's and the parameters' properties, with what the tool adds
    /// (`adding`, e.g. its source and `wait`); `requiring` names which of
    /// those the tool needs. No property is required by the descriptor: a
    /// band can come from the viewer's selection, and a parameter without a
    /// default is refused by the runner, by name.
    public static func inputSchema(of descriptor: AnalysisDescriptor,
                                   adding: [String: JSONValue] = [:],
                                   requiring: [String] = []) -> JSONValue {
        var properties = adding
        if let band = bandProperty(descriptor.inputs.band) { properties["band"] = band }
        for parameter in descriptor.parameters { properties[parameter.name] = parameter.schemaProperty }
        var schema: [String: JSONValue] = [
            "type": .string("object"),
            "properties": .object(properties),
            "additionalProperties": .bool(false),
        ]
        if !requiring.isEmpty { schema["required"] = .array(requiring.map { .string($0) }) }
        return .object(schema)
    }

    static func bandProperty(_ need: AnalysisDescriptor.Need) -> JSONValue? {
        let without: String
        switch need {
        case .none: return nil
        case .required: without = "Needed: without it, the band selected in the viewer, and none selected is refused."
        case .optional: without = "Without it, the whole spectrum — even with a band selected in the viewer (check_analysis says so)."
        }
        return .object([
            "type": .string("array"),
            "items": .object(["type": .string("number")]),
            "minItems": .int(2),
            "maxItems": .int(2),
            "description": .string("The band to work in, [from, to], in the spectral unit the viewer shows. \(without)"),
        ])
    }

    // MARK: - The tool's description

    /// What it does, how, where it runs and what it gives, in the
    /// descriptor's words.
    public static func description(of descriptor: AnalysisDescriptor) -> String {
        var parts = [descriptor.summary, "Method: \(sentence(descriptor.method))"]
        switch descriptor.engine {
        case .native(let basedOn):
            parts.append("Runs on this Mac, for everyone: a port of `\(basedOn)`, held to it by golden tests.")
        case .canfar(let needs, let runs, _):
            let place: String
            switch runs {
            case .session: place = "on the person's Remote Compute session"
            case .job: place = "as a headless job"
            case .either(let above): place = "on the person's Remote Compute session, or as a headless job above \(above) sources"
            }
            let packages = needs.isEmpty ? "" : ", with \(needs.joined(separator: ", "))"
            parts.append("Runs on CANFAR \(place)\(packages).")
        }
        parts.append("Gives \(outputs(descriptor.outputs)).")
        let time = descriptor.usualSeconds
        let started = descriptor.engine.kind == .canfar ? " once its session is up" : ""
        parts.append("Usually \(time.lowerBound == time.upperBound ? "\(time.lowerBound)" : "\(time.lowerBound)–\(time.upperBound)") s\(started).")
        return parts.joined(separator: " ")
    }

    private static func outputs(_ outputs: [AnalysisDescriptor.Output]) -> String {
        outputs.map { output in
            let name = "`\(output.keys.pattern)`"
            let what: String
            switch output.kind {
            case .value(let unit):
                what = unit == .none ? "\(name) (\(output.title))"
                    : output.hasSigma ? "\(name) (\(output.title), \(unit.description), ± σ)" : "\(name) (\(output.title), \(unit.description), no σ)"
            case .text: what = "\(name) (\(output.title), in words)"
            case .series: what = "the series \(name) (\(output.title))"
            case .product(let fileExtension): what = "the product \(name) (\(output.title), .\(fileExtension))"
            }
            return output.optional ? "\(what) when it can" : what
        }.joined(separator: "; ")
    }

    private static func sentence(_ text: String) -> String {
        text.hasSuffix(".") ? text : text + "."
    }

    // MARK: - The manual's table

    /// The markers around the generated table in a manual chapter.
    public static let manualBegin = "<!-- analyses: generated from AnalysisCatalog; edit the descriptors, not this table -->"
    public static let manualEnd = "<!-- analyses: end -->"

    /// The catalogue as a Markdown table, every text through `localize`
    /// (the English is the key), as the manual's chapter shows it.
    public static func manualTable(_ catalog: AnalysisCatalog, localize: (String) -> String = { $0 }) -> String {
        let header = ["Analysis", "Where it runs", "What it does", "How", "Tool"].map(localize)
        func row(_ cells: [String]) -> String {
            "| " + cells.map { $0.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ") }
                .joined(separator: " | ") + " |"
        }
        var lines = [row(header), "|" + String(repeating: "---|", count: header.count)]
        for descriptor in catalog.all {
            let place = localize(descriptor.engine.kind == .native ? "On this Mac" : "On CANFAR")
            let cells = ["**\(localize(descriptor.title))**", place, localize(descriptor.summary),
                         localize(descriptor.method), "`\(descriptor.id)`"]
            lines.append(row(cells))
        }
        return lines.joined(separator: "\n")
    }

    /// `chapter` with the text between the markers replaced by `table`; nil
    /// when it has no markers, or they are out of order.
    public static func replacingManualTable(in chapter: String, with table: String) -> String? {
        guard let begin = chapter.range(of: manualBegin), let end = chapter.range(of: manualEnd),
              begin.upperBound <= end.lowerBound else { return nil }
        return chapter.replacingCharacters(in: begin.upperBound..<end.lowerBound, with: "\n" + table + "\n")
    }

    /// Every text of `catalog` the person reads, to be translated: titles,
    /// summaries, methods, parameter and option titles and help, output
    /// titles, and the manual table's own words.
    public static func texts(of catalog: AnalysisCatalog) -> [String] {
        var texts = ["Analysis", "Where it runs", "What it does", "How", "Tool", "On this Mac", "On CANFAR"]
        for descriptor in catalog.all {
            texts += [descriptor.title, descriptor.summary, descriptor.method]
            for parameter in descriptor.parameters {
                texts += [parameter.title, parameter.help]
                if case .choice(let options, _) = parameter.kind { texts += options.map(\.title) }
            }
            texts += descriptor.outputs.map(\.title)
        }
        // What is said before and after a run, and what can be done about it (plan 59).
        texts += AnalysisWording.texts
        var seen: Set<String> = []
        return texts.filter { seen.insert($0).inserted }
    }
}
