// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
@testable import VerbinalKit
import XCTest

/// The catalogue, its checks, and what is generated from a descriptor
/// (plan 55 2.1): the schema says what the descriptor says, and nothing else.
final class AnalysisCatalogTests: XCTestCase {
    private let fit = SpectrumAnalyses.fitLineProfile

    func testTheStandardCatalogueHoldsAndEachSchemaIsOneAClientTakes() {
        XCTAssertEqual(AnalysisCatalog.problems(in: AnalysisCatalog.standard.all), [])
        for descriptor in AnalysisCatalog.standard.all {
            XCTAssertEqual(ToolInputSchema.problems(in: AnalysisSchema.inputSchema(of: descriptor)), [], descriptor.id)
        }
    }

    func testEachSchemaIsItsDescriptor() throws {
        for descriptor in AnalysisCatalog.standard.all {
            let schema = AnalysisSchema.inputSchema(of: descriptor)
            var expected = Set(descriptor.parameters.map(\.name))
            if descriptor.inputs.band != .none { expected.insert("band") }
            XCTAssertEqual(Set(ToolInputSchema.propertyNames(schema)), expected, descriptor.id)
            XCTAssertEqual(schema.objectValue?["additionalProperties"], .bool(false))
            let properties = try XCTUnwrap(ToolInputSchema.properties(schema))
            for parameter in descriptor.parameters {
                let property = try XCTUnwrap(properties[parameter.name]?.objectValue, parameter.name)
                XCTAssertEqual(property["description"]?.stringValue?.hasPrefix(parameter.help), true, parameter.name)
                switch parameter.kind {
                case .integer(let range, let value):
                    XCTAssertEqual(property["type"], .string("integer"))
                    XCTAssertEqual(property["minimum"], .int(range.lowerBound))
                    XCTAssertEqual(property["maximum"], .int(range.upperBound))
                    XCTAssertEqual(property["default"], value.map { .int($0) })
                case .choice(let options, let value):
                    XCTAssertEqual(property["type"], .string("string"))
                    XCTAssertEqual(property["enum"], .array(options.map { .string($0.id) }))
                    XCTAssertEqual(property["default"], .string(value))
                case .number(_, let range, let value):
                    XCTAssertEqual(property["type"], .string("number"))
                    XCTAssertEqual(property["minimum"], range.map { .double($0.lowerBound) })
                    XCTAssertEqual(property["maximum"], range.map { .double($0.upperBound) })
                    XCTAssertEqual(property["default"], value.map { .double($0) })
                case .flag(let value):
                    XCTAssertEqual(property["type"], .string("boolean"))
                    XCTAssertEqual(property["default"], .bool(value))
                case .numbers(_, let max), .ranges(_, let max):
                    XCTAssertEqual(property["type"], .string("array"))
                    XCTAssertEqual(property["maxItems"], .int(max))
                }
            }
        }
    }

    func testTheToolAddsItsOwnPropertiesAndNeedsOnlyWhatItSays() {
        let schema = AnalysisSchema.inputSchema(
            of: fit, adding: ["source": .object(["type": .string("string")])], requiring: ["source"])
        XCTAssertEqual(ToolInputSchema.problems(in: schema), [])
        XCTAssertTrue(ToolInputSchema.propertyNames(schema).contains("source"))
        XCTAssertEqual(schema.objectValue?["required"], .array([.string("source")]))
        XCTAssertNil(AnalysisSchema.inputSchema(of: fit).objectValue?["required"], "a band can come from the viewer")
    }

    func testTheDescriptionSaysWhereItRunsWhatItNeedsAndWhatItGives() {
        let text = AnalysisSchema.description(of: fit)
        XCTAssertTrue(text.hasPrefix(fit.summary))
        XCTAssertTrue(text.contains("Runs on CANFAR on the person's Remote Compute session, with numpy, scipy, astropy."))
        for output in fit.outputs { XCTAssertTrue(text.contains("`\(output.keys.pattern)`"), output.name) }
        XCTAssertTrue(text.contains("Usually 5–20 s once its session is up."))
    }

    func testAMalformedDescriptorIsNamedWithWhatIsWrong() {
        let bad = AnalysisDescriptor(
            id: "fit_line", version: "1.0", title: "Fit", summary: "No full stop", method: "least squares",
            area: .spectrum, engine: .canfar(needs: [], runs: .either(jobAboveInputs: 1), calls: "fit"), inputs: .oneSpectrum,
            parameters: [
                .init("band", "Band", .flag(default: false), help: "Clashes."),
                .init("shape", "Shape", .choice([.init("a", "A"), .init("b", "B")], default: "c"), help: "Bad default."),
                .init("count", "Count", .integer(range: 1...3, default: 4), help: "Out of range."),
                .init("Count", "Count", .flag(default: true), help: "Not camel case."),
            ],
            outputs: [], usualSeconds: 1...2)
        let problems = AnalysisCatalog.problems(in: [bad, bad])
        for expected in [
            "fit_line is listed twice",
            "fit_line: its id does not start with spec_, its area's prefix",
            "fit_line: its version 1.0 is not major.minor.patch",
            "fit_line: its summary is not a sentence ending in a full stop",
            "fit_line: a job above 1 inputs is always a job: say .job",
            "fit_line: parameter band takes a name every analysis tool uses",
            "fit_line: parameter shape's default is not one of its options",
            "fit_line: parameter count's default is out of its range",
            "fit_line: parameter Count is not lower camel case",
            "fit_line: it gives nothing",
        ] {
            XCTAssertTrue(problems.contains(expected), "missing: \(expected) in \(problems)")
        }
    }

    // MARK: - Parameters

    func testAParameterTakesItsValueTheWayItSaysAndFillsItsDefault() throws {
        let components = try XCTUnwrap(fit.parameter("components"))
        XCTAssertEqual(components.checked(.double(2)), .success(.int(2)))
        XCTAssertEqual(components.checked(nil), .success(.int(1)))
        XCTAssertEqual(components.checked(.null), .success(.int(1)))
        XCTAssertEqual(components.checked(.double(1.5)), .failure(.notA("a whole number")))
        XCTAssertEqual(components.checked(.int(4)), .failure(.outOfRange(lower: 1, upper: 3)))
        XCTAssertEqual(components.checked(.int(4)).problem?.english, "must be from 1 to 3")

        let profile = try XCTUnwrap(fit.parameter("profile"))
        XCTAssertEqual(profile.checked(.string("voigt")), .success(.string("voigt")))
        XCTAssertEqual(profile.checked(.string("lorentz")), .failure(.notAnOption(["gaussian", "voigt"])))

        let centres = try XCTUnwrap(fit.parameter("centres"))
        XCTAssertEqual(centres.checked(nil), .success(.array([])))
        XCTAssertEqual(centres.checked(.array([.int(6563)])), .success(.array([.double(6563)])))
        XCTAssertEqual(centres.checked(.array([.int(1), .int(2), .int(3), .int(4)])), .failure(.tooMany(max: 3)))
        XCTAssertEqual(centres.checked(.array([.string("Ha")])), .failure(.notA("a list of numbers")))

        let width = AnalysisParameter("width", "Width", .number(unit: .fixed("km/s"), range: 0...500, default: nil), help: "W.")
        XCTAssertTrue(width.isRequired)
        XCTAssertEqual(width.checked(nil), .failure(.missing))
        XCTAssertEqual(width.checked(.int(20)), .success(.double(20)))
        XCTAssertEqual(width.schemaProperty.objectValue?["description"], .string("W. In km/s."))

        // Plan 66 P2: ranges of the axis, a baseline's line windows — [from, to] pairs, none by
        // default; a pair given high first is taken low first; an empty one is no range.
        let exclude = AnalysisParameter("exclude", "Leave out", .ranges(unit: .spectral, max: 2), help: "The lines.")
        XCTAssertFalse(exclude.isRequired)
        XCTAssertEqual(exclude.checked(nil), .success(.array([])))
        XCTAssertEqual(exclude.checked(.array([.array([.int(6555), .double(6570.5)])])),
                       .success(.array([.array([.double(6555), .double(6570.5)])])))
        XCTAssertEqual(exclude.checked(.array([.array([.int(6570), .int(6555)])])),
                       .success(.array([.array([.double(6555), .double(6570)])])), "low first")
        XCTAssertEqual(exclude.checked(.array([.array([.int(6555), .int(6555)])])), .failure(.notA("a list of [from, to] ranges")))
        XCTAssertEqual(exclude.checked(.array([.int(6555), .int(6570)])), .failure(.notA("a list of [from, to] ranges")))
        XCTAssertEqual(exclude.checked(.array(Array(repeating: .array([.int(1), .int(2)]), count: 3))), .failure(.tooMany(max: 2)))
        let property = exclude.schemaProperty.objectValue
        XCTAssertEqual(property?["type"], .string("array"))
        XCTAssertEqual(property?["maxItems"], .int(2))
        XCTAssertEqual(property?["items"]?.objectValue?["minItems"], .int(2))
        XCTAssertEqual(property?["items"]?.objectValue?["maxItems"], .int(2))
        XCTAssertEqual(property?["description"], .string("The lines. In the spectral unit the viewer shows."))

        // Plan 66 P1: an optional number, moments' rms, is neither required nor defaulted:
        // given nothing, nothing — as found by the first moments test, which was refused without it.
        let rms = try XCTUnwrap(SpectrumAnalyses.lineMoments.parameter("rms"))
        XCTAssertFalse(rms.isRequired)
        XCTAssertEqual(rms.checked(nil), .success(.null))
        XCTAssertEqual(rms.checked(.double(0.05)), .success(.double(0.05)))
        XCTAssertNoThrow(try AnalysisRunner(catalog: .standard, engines: [], newRunID: { "r" })
            .call(for: AnalysisRequest(analysis: "spec_line_moments", inputs: [.init(identity: "vos:co.ecsv", name: "co.ecsv")],
                                       band: .init(lower: 230.531, upper: 230.555, unit: "GHz"))))
        // Plan 68 T5: an assistant is told where the rms and the baseline's channels come from.
        let channels = try XCTUnwrap(SpectrumAnalyses.lineMoments.parameter("baselineChannels"))
        XCTAssertFalse(channels.isRequired)
        XCTAssertEqual(channels.checked(nil), .success(.null))
        XCTAssertEqual(channels.checked(.double(6137)), .success(.int(6137)), "a whole number, as a tool may send it")
        XCTAssertEqual(channels.checked(.int(1)), .failure(.outOfRange(lower: 2, upper: 100_000_000)))
        // Each with its own rule: QA 2026-11-14 read "else its latest run" for the channels, which only its product gives.
        for (parameter, value, rule) in [(rms, "rms", "else that analysis's latest run on it, for a spectrum without usable errors only"),
                                         (channels, "channels", "on that run's product only")] {
            guard case .string(let text)? = parameter.schemaProperty.objectValue?["description"] else { return XCTFail(parameter.name) }
            XCTAssertTrue(text.contains("Not given, it is spec_baseline's `\(value)`, from the run that made the spectrum"), text)
            XCTAssertTrue(text.contains(rule), text)
            XCTAssertTrue(text.contains("null leaves it out"), text)
        }
    }

    /// Plan 68 T5: a value suggested from another analysis's run names one
    /// that analysis gives, or the catalogue is refused.
    func testAValueSuggestedFromARunIsOneThatRunGives() {
        XCTAssertEqual(AnalysisCatalog.problems(in: AnalysisCatalog.standard.all), [])
        let wrong = AnalysisDescriptor(
            id: "spec_wants", version: "1.0.0", title: "Wants", summary: "Takes a value.", method: "none", area: .spectrum,
            engine: .canfar(needs: [], runs: .session, calls: "wants"), inputs: .oneSpectrum,
            parameters: [.init("width", "Width", .number(unit: .none, range: nil, default: nil), help: "A width.",
                               suggested: .fromRun(analysis: "spec_baseline", value: "width", rule: .onItsProduct), optional: true)],
            outputs: [.init("n", "N", .value(.none))], usualSeconds: 1...2)
        XCTAssertEqual(AnalysisCatalog.problems(in: [SpectrumAnalyses.baseline, wrong]),
                       ["spec_wants: width is suggested from spec_baseline's width, which it does not give"])
    }

    /// An output that is itself a σ says so, and is said at two figures
    /// (seen live 2026-11-12: "2.41264e-05"); its name keeps the recipes'
    /// rule, `…Sigma`, so a new one cannot be missed.
    func testEveryOutputThatIsASigmaSaysSo() {
        for descriptor in AnalysisCatalog.standard.all {
            for output in descriptor.outputs {
                XCTAssertEqual(output.isUncertainty, output.name.hasSuffix("Sigma"), "\(descriptor.id).\(output.name)")
            }
        }
    }

    // MARK: - The manual

    func testTheManualTableIsTheCatalogueInThePersonsWords() throws {
        let table = AnalysisSchema.manualTable(.standard) { "«\($0)»" }
        let lines = table.split(separator: "\n")
        XCTAssertEqual(lines.count, 2 + AnalysisCatalog.standard.all.count)
        XCTAssertTrue(lines[0].hasPrefix("| «Analysis» | «Where it runs» |"))
        XCTAssertTrue(table.contains("| **«Fit line profile»** | «On CANFAR» | «\(fit.summary)» |"))
        XCTAssertTrue(table.contains("| `spec_fit_line_profile` |"), "the tool's name is never translated")

        let chapter = "# Spec Viewer\n\n\(AnalysisSchema.manualBegin)\nold\n\(AnalysisSchema.manualEnd)\n"
        let replaced = try XCTUnwrap(AnalysisSchema.replacingManualTable(in: chapter, with: "new"))
        XCTAssertEqual(replaced, "# Spec Viewer\n\n\(AnalysisSchema.manualBegin)\nnew\n\(AnalysisSchema.manualEnd)\n")
        XCTAssertNil(AnalysisSchema.replacingManualTable(in: "# no markers", with: "new"))
    }

    func testEveryTextThePersonReadsIsListedOnceForTranslation() {
        let texts = AnalysisSchema.texts(of: .standard)
        XCTAssertEqual(texts.count, Set(texts).count)
        for text in [fit.title, fit.summary, fit.method, "Components", "Voigt", "Reduced χ²", "On CANFAR"] {
            XCTAssertTrue(texts.contains(text), text)
        }
        XCTAssertFalse(texts.contains(fit.id), "a tool's name is not translated")
    }

    /// A CANFAR descriptor names its packages; `requirements.json`, shipped
    /// with the recipes, alone says their versions (one list, DRY).
    func testEveryPackageACanfarAnalysisNeedsIsInTheRecipesRequirements() throws {
        let requirements = RecipesFolder.url("Resources/verbinal_analysis/requirements.json")
        guard FileManager.default.fileExists(atPath: requirements.path) else {
            throw XCTSkip("the recipes are not beside this checkout of the kit")
        }
        let listed = try XCTUnwrap(
            (try JSONSerialization.jsonObject(with: Data(contentsOf: requirements)) as? [String: Any])?["packages"] as? [[String: Any]])
        let names = Set(listed.compactMap { $0["name"] as? String })
        for descriptor in AnalysisCatalog.standard.analyses(.canfar) {
            XCTAssertEqual(Set(descriptor.engine.needs).subtracting(names), [], descriptor.id)
        }
    }

    /// Each CANFAR descriptor has its recipe, `recipes/<id>.py`, of its
    /// version and needing what it says: the descriptor and the recipe
    /// cannot drift apart.
    func testEveryCanfarAnalysisHasItsRecipeOfItsVersionNeedingWhatItSays() throws {
        let recipes = RecipesFolder.url("Resources/verbinal_analysis/recipes")
        guard FileManager.default.fileExists(atPath: recipes.path) else {
            throw XCTSkip("the recipes are not beside this checkout of the kit")
        }
        for descriptor in AnalysisCatalog.standard.analyses(.canfar) {
            let file = recipes.appendingPathComponent("\(descriptor.id).py")
            // Its own error says why it could not be read, and names the file.
            let text = try String(contentsOf: file, encoding: .utf8)
            XCTAssertTrue(text.contains(#"ANALYSIS = "\#(descriptor.id)""#), descriptor.id)
            XCTAssertTrue(text.contains(#"VERSION = "\#(descriptor.version)""#), "\(descriptor.id): the recipe's VERSION is the descriptor's")
            let needs = descriptor.engine.needs.map { "\"\($0)\"" }.joined(separator: ", ")
            XCTAssertTrue(text.contains("NEEDS = [\(needs)]"), "\(descriptor.id): the recipe's NEEDS are the descriptor's (\(needs))")
            // Its code as Python calls the function on arrays with the parameters by name, and names what it found.
            // One spectrum: (x, y, sigma, …); several: the lists, (xs, ys, sigmas, …), with same_units.
            let several = descriptor.inputs.count.upperBound > 1
            let arrays = several ? "xs, ys, sigmas" : "x, y, sigma"
            guard case .canfar(_, _, let calls) = descriptor.engine,
                  let def = text.range(of: "def \(calls)\\(\(arrays), [^\n]*\\):\n", options: .regularExpression) else {
                XCTFail("\(descriptor.id): no def of its function on arrays (\(arrays), then keywords)")
                continue
            }
            if several {
                XCTAssertTrue(text.contains("def same_units(sources):"), "\(descriptor.id): it puts its spectra in one's units (same_units)")
            }
            for parameter in descriptor.parameters {
                XCTAssertTrue(text[def].contains(" \(parameter.name)="), "\(descriptor.id): \(parameter.name) is a keyword of its function")
            }
            XCTAssertTrue(text.contains("def measured(found, source):"), "\(descriptor.id): it names what it found (measured)")
        }
    }

    /// The repository's root: said once, in `RecipesFolder`.
    private static let repository = RecipesFolder.repository

    /// The app shows a descriptor's texts by looking each one up as a key,
    /// which the string extraction cannot see: this is what keeps a new
    /// analysis from reaching a French Mac in English.
    func testEveryTextThePersonReadsHasItsFrench() throws {
        let french = try Self.french()
        let untranslated = AnalysisSchema.texts(of: .standard).filter { (french[$0] ?? "").isEmpty }
        XCTAssertEqual(untranslated, [], "add their French to Localizable.xcstrings")
    }

    /// The manual's chapter 18, Remote Analysis, holds the catalogue's table, in English and in
    /// French, as the app says it (plan 59): a descriptor changed and its
    /// chapter not is a failure. `VERBINAL_WRITE_MANUAL=1` writes the tables.
    func testTheManualChaptersHoldTheCataloguesTable() throws {
        let french = try Self.french()
        let languages: [(String, (String) -> String)] = [("en", { $0 }), ("fr", { french[$0] ?? $0 })]
        for (language, localize) in languages {
            let url = Self.repository.appendingPathComponent("docs/manual/\(language)/18-remote-analysis.md")
            let chapter = try String(contentsOf: url, encoding: .utf8)
            let table = AnalysisSchema.manualTable(.standard, localize: localize)
            let expected = try XCTUnwrap(AnalysisSchema.replacingManualTable(in: chapter, with: table),
                                         "\(language): the chapter has no table markers")
            if ProcessInfo.processInfo.environment["VERBINAL_WRITE_MANUAL"] == "1", expected != chapter {
                try expected.write(to: url, atomically: true, encoding: .utf8)
                continue
            }
            XCTAssertEqual(chapter, expected, "\(language): the chapter's table is not the catalogue's — run the kit's tests with VERBINAL_WRITE_MANUAL=1")
        }
    }

    /// Every key of the app's string catalogue with its French, as the app
    /// looks a descriptor's texts up; skipped without the app beside the kit.
    private static func french() throws -> [String: String] {
        let catalogue = repository.appendingPathComponent("Verbinal/Resources/Localizable.xcstrings")
        guard FileManager.default.fileExists(atPath: catalogue.path) else {
            throw XCTSkip("the app's string catalogue is not beside this checkout of the kit")
        }
        let strings = try XCTUnwrap(
            (try JSONSerialization.jsonObject(with: Data(contentsOf: catalogue)) as? [String: Any])?["strings"] as? [String: Any])
        return strings.compactMapValues { entry in
            let unit = (((entry as? [String: Any])?["localizations"] as? [String: Any])?["fr"] as? [String: Any])?["stringUnit"] as? [String: Any]
            return unit?["value"] as? String
        }
    }
}

private extension Result {
    var problem: Failure? {
        if case .failure(let failure) = self { return failure }
        return nil
    }
}
