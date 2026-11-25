// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import VerbinalKit
import XCTest
@testable import Verbinal

/// The person and an assistant have the same reach (plan 59, rule 3; 0.5):
/// every choice is in the form and the tool's schema; every caution is in
/// the form and `check_analysis`, the same list in the same order; every
/// kind of remedy has its button and its tool form, and either gives the
/// same run; every fact of a source has its control and `set_spectrum_facts`
/// takes it. Fails when one is added to only one side.
@MainActor
final class AnalysisParityGuardrailTests: XCTestCase {
    private let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(),
                                        budget: ProposalBudget(limit: 99))
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("parity-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    /// Spectra with errors (a, b, c), one without (bare), and one normalized without (norm), 6550–6580 Å,
    /// none saying air or vacuum.
    /// `viewer`: in Spec Viewer, for its own tools; else in Remote Analysis's workspace, the analyses'.
    private func opened(_ names: [String] = ["a", "b", "c", "bare"], viewer: Bool = false) async throws -> AppState {
        let state = AppState()
        for name in names {
            let bare = name == "bare" || name == "norm"
            var text = name == "norm" ? "wavelength [Angstrom],flux [normalized]\n"
                : bare ? "wavelength [Angstrom],flux [Jy]\n" : "wavelength [Angstrom],flux [Jy],err\n"
            for step in 0...30 { text += "\(6550 + step),\(1 + (step == 15 ? 1 : 0))" + (bare ? "\n" : ",0.1\n") }
            let url = folder.appendingPathComponent("\(name).csv")
            try Data(text.utf8).write(to: url)
            // The analyses' sources: Remote Analysis's workspace (plan 69).
            _ = await (viewer ? state.specViewer : state.analysisWorkspace).openItem(url)
        }
        return state
    }

    private func call(_ state: AppState, _ name: String, _ args: [String: JSONValue]) async throws -> (ok: Bool, body: [String: Any], text: String) {
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == name }, name)
        let result = await tool.invoke(arguments: try JSONEncoder().encode(args), context: context)
        if case .data(let data) = result {
            return (true, (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:], String(decoding: data, as: UTF8.self))
        }
        return (false, [:], "\(result)")
    }

    // MARK: - Choices (M1)

    func testEveryChoiceIsAPropertyOfItsToolAndAFieldOfItsForm() throws {
        let tools = AppState().makeAgentTools()
        for descriptor in AnalysisCatalog.standard.all {
            let tool = try XCTUnwrap(tools.first { $0.definition.name == descriptor.id }, descriptor.id)
            guard case .object(let schema) = tool.definition.inputSchema, case .object(let properties)? = schema["properties"] else {
                return XCTFail("\(descriptor.id): no properties")
            }
            for parameter in descriptor.parameters {
                XCTAssertNotNil(properties[parameter.name], "\(descriptor.id).\(parameter.name) is not in its tool's schema")
                // The form's field shows the value the tool would be given, and reads back what it shows.
                let shown = AnalysisParameterField.text(parameter.defaultValue)
                if case .numbers = parameter.kind { XCTAssertEqual(AnalysisParameterField.numbers(shown) ?? .array([]), parameter.defaultValue) }
                if case .number = parameter.kind { XCTAssertEqual(AnalysisParameterField.number(shown), parameter.defaultValue) }
            }
        }
    }

    // MARK: - Cautions (M2)

    func testTheFormAndCheckAnalysisSayTheSameCautionsInTheSameOrder() async throws {
        // The last, selected for an analysis of one, is normalized and has no errors (plan 68 T2).
        let state = try await opened(["a", "b", "c", "bare", "norm"])
        let viewer = state.analysisWorkspace
        // a in vacuum and heliocentric, b in air and barycentric, the rest saying nothing: every check meets its case —
        // media mixed and unknown among known, frames mixed, some not to be put in one, and (correction off) corrections mixed.
        for (key, medium, frame) in [("a.csv", "vacuum", "heliocentric"), ("b.csv", "air", "barycentric")] {
            let said = try await call(state, "set_analysis_source_facts", ["source": .string(key), "medium": .string(medium), "frame": .string(frame)])
            XCTAssertTrue(said.ok, said.text)
        }
        let velocity = SpectrumAnalyses.radialVelocity
        state.analyses.inspector.set(.string("none"), for: try XCTUnwrap(velocity.parameter("correction")), in: velocity.id)
        var seen: Set<String> = []
        // An analysis of one, on the last spectrum (normalized, no errors) and on the first (Jy with errors, its
        // continuum at 1: off zero, QA 2026-11-14).
        let cases = AnalysisCatalog.standard.all.flatMap { descriptor in
            descriptor.inputs.count.upperBound > 1 ? [(descriptor, UUID?.none)]
                : [(descriptor, viewer.sources.last?.id), (descriptor, viewer.sources.first?.id)]
        }
        for (descriptor, selected) in cases {
            let model = state.analyses.inspector
            model.chosen = descriptor.id
            let ids = AppState.openSources(of: .spectrum, in: viewer).map(\.id)
            if descriptor.inputs.count.upperBound > 1 {
                for id in ids { model.tick(id, true, in: descriptor.id, among: ids, upTo: descriptor.inputs.count.upperBound) }
            } else {
                viewer.selectedID = selected
            }
            if descriptor.inputs.band != .none { viewer.display.band = 6552...6578 }
            let form = model.cautions(of: AnalysisInspector.setup(descriptor, state))
            let checked = try await call(state, CheckAnalysisTool.name,
                                         AnalysisInspector.setup(descriptor, state).toolArguments(in: viewer)
                                            .merging(["analysis": .string(descriptor.id)]) { $1 })
            XCTAssertTrue(checked.ok, "\(descriptor.id): \(checked.text)")
            let answered = (checked.body["cautions"] as? [[String: Any]] ?? []).map { "\($0["code"] ?? "") \($0["text"] ?? "")" }
            XCTAssertEqual(answered, form.map { "\($0.code) \($0.text)" }, "\(descriptor.id): the form and check_analysis differ")
            for caution in form {
                seen.insert(caution.code)
                XCTAssertNotNil(caution.saying(analysis: descriptor.id), "\(descriptor.id) \(caution.code) has no wording: the person would read English")
            }
            viewer.display.band = nil
        }
        XCTAssertEqual(seen, Set(AnalysisCautions.Check.allCases.map(\.code)), "every caution this build can say was met here")
    }

    // MARK: - Remedies (M3)

    /// Each kind of remedy, pressed and called: the same setup either way.
    func testEveryKindOfRemedyHasItsButtonAndItsToolFormAndBothGiveTheSameRun() async throws {
        let fit = SpectrumAnalyses.fitLineProfile, stack = SpectrumAnalyses.stackEpochs
        let band = AnalysisBand(lower: 6555, upper: 6575, unit: "Angstrom")
        let cases: [(AnalysisRemedy.Kind, AnalysisDescriptor, (AppState) -> AnalysisRemedy)] = [
            (.parameter, fit, { _ in AnalysisRemedy(code: "fewerDraws", text: "", set: ["draws": .int(50), "components": .int(2)]) }),
            (.band, fit, { _ in AnalysisRemedy(code: "narrow", text: "", band: .band(band)) }),
            (.band, SpectrumAnalyses.normalizeContinuum, { _ in AnalysisRemedy(code: "useWholeSpectrum", text: "", band: .whole) }),
            (.fact, fit, { state in
                AnalysisRemedy(code: "inAir", text: "", facts: [.init(source: state.analysisWorkspace.sources[1].identity, facts: SourceFacts(medium: .air))])
            }),
            (.leaveOut, stack, { state in AnalysisRemedy(code: "leaveOut", text: "", leaveOut: [state.analysisWorkspace.sources[0].identity]) }),
            (.runAgain, fit, { _ in AnalysisRemedy(code: "moreComponents", text: "", set: ["components": .int(2)], run: true) }),
        ]
        var covered: Set<AnalysisRemedy.Kind> = []
        for (kind, descriptor, make) in cases {
            let pressed = try await opened(["a", "b", "c"]), called = try await opened(["a", "b", "c"])
            for state in [pressed, called] {
                state.analysisWorkspace.selectedID = state.analysisWorkspace.sources[1].id
                state.analysisWorkspace.display.band = 6552...6578
                state.analyses.inspector.chosen = descriptor.id
            }
            let remedy = make(pressed)
            XCTAssertTrue(remedy.kinds.contains(kind), "\(kind)")
            covered.formUnion(remedy.kinds)
            XCTAssertEqual(remedy.problems(for: descriptor), [], "\(kind)")

            // The button.
            let runs = AnalysisRemedies.apply(remedy, to: descriptor, in: pressed)
            XCTAssertEqual(runs, remedy.run, "\(kind): the button runs again only when it says so")
            let byButton = AnalysisInspector.setup(descriptor, pressed)

            // The tool form, made from the setup before it was applied.
            let calls = AnalysisRemedies.calls(remedy, for: AnalysisInspector.setup(descriptor, called), in: called.analysisWorkspace)
            XCTAssertEqual(calls.last?.tool, descriptor.id, "\(kind): the last call runs the analysis")
            for step in calls.dropLast() {
                let made = try await call(called, step.tool, step.arguments)
                XCTAssertTrue(made.ok, "\(kind) \(step.tool): \(made.text)")
            }
            let byTool = try called.analysisSetup(descriptor, try XCTUnwrap(calls.last).arguments)

            XCTAssertEqual(byTool.sources.map(\.identity), byButton.sources.map(\.identity), "\(kind): sources")
            XCTAssertEqual(byTool.sources.map(\.facts), byButton.sources.map(\.facts), "\(kind): facts")
            XCTAssertEqual(byTool.band.flatMap { $0.range(in: .angstroms) }.map { [$0.lowerBound.rounded(), $0.upperBound.rounded()] },
                           byButton.band.flatMap { $0.range(in: .angstroms) }.map { [$0.lowerBound.rounded(), $0.upperBound.rounded()] },
                           "\(kind): band")
            XCTAssertEqual(byTool.parameters, byButton.parameters, "\(kind): parameters")
        }
        XCTAssertEqual(covered, Set(AnalysisRemedy.Kind.allCases), "a kind of remedy with no case here has no proven button or tool form")
    }

    // MARK: - Source facts (M4)

    func testEveryFactHasItsControlAndSetSpectrumFactsTakesIt() async throws {
        let state = try await opened(["a"], viewer: true)
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == SetSpectrumFactsTool.name })
        guard case .object(let schema) = tool.definition.inputSchema, case .object(let properties)? = schema["properties"] else {
            return XCTFail("no properties")
        }
        // Remote Analysis's twin takes each fact too (plan 69 D3).
        let twin = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == AnalysisViewTools.setFacts.name })
        guard case .object(let twinSchema) = twin.definition.inputSchema, case .object(let twinProperties)? = twinSchema["properties"] else {
            return XCTFail("no properties")
        }
        let open = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == "open_spectrum" })
        guard case .object(let openSchema) = open.definition.inputSchema, case .object(let openProperties)? = openSchema["properties"] else {
            return XCTFail("no properties")
        }
        let source = state.specViewer.sources[0]
        for name in SourceFacts.Name.allCases {
            XCTAssertNotNil(properties[name.rawValue], "set_spectrum_facts takes no \(name)")
            XCTAssertNotNil(twinProperties[name.rawValue], "set_analysis_source_facts takes no \(name)")
            XCTAssertNotNil(openProperties[name.rawValue], "open_spectrum takes no \(name)")
            let values = SpecSourceFactsSection.values(name, of: source)
            XCTAssertFalse(values.isEmpty, "the Source pane has no values for \(name)")
            XCTAssertFalse(SpecSourceFactsSection.title(name).isEmpty)
            for value in values where name != .magnitudes {
                XCTAssertNoThrow(try SourceFacts().changing([name: .set(value)]), "\(name) \(value): the pane offers what the tool refuses")
            }
        }
        // Said in the pane's way, read back by the tool; given back by the tool, the pane follows.
        state.specViewer.setFacts(SpecSourceFactsSection.facts(source.facts, .medium, .said("vacuum")), of: source.id)
        let view = try await call(state, "get_spec_view", [:])
        let facts = ((view.body["sources"] as? [[String: Any]])?.first?["facts"] as? [[String: Any]]) ?? []
        XCTAssertEqual(facts.first { $0["name"] as? String == "medium" }?["origin"] as? String, "said")
        let back = try await call(state, SetSpectrumFactsTool.name, ["medium": .string("file")])
        XCTAssertTrue(back.ok, back.text)
        XCTAssertNil(state.specViewer.sources[0].facts.medium)
        XCTAssertEqual(state.specViewer.sources[0].shownFacts.first?.origin, .taken)
    }

    /// The person, 2026-11-12: what an assistant says is the assistant's —
    /// "it is the author, even it follows human user guides" — with the
    /// robot, never "You said"; kept so with the project. What the person says
    /// after is theirs.
    func testAFactAnAssistantSaysIsTheAssistantsAndKeptSo() async throws {
        let state = try await opened(["a"])
        let said = try await call(state, AnalysisViewTools.setFacts.name, ["medium": .string("vacuum")])
        XCTAssertTrue(said.ok, said.text)
        let view = try await call(state, "get_analysis_view", [:])
        let medium = (((view.body["sources"] as? [[String: Any]])?.first?["facts"] as? [[String: Any]]) ?? [])
            .first { $0["name"] as? String == "medium" }
        XCTAssertEqual(medium?["origin"] as? String, "said")
        XCTAssertEqual(medium?["by"] as? String, "assistant")
        let shown = try XCTUnwrap(state.analysisWorkspace.sources[0].shownFacts.first { $0.name == .medium })
        XCTAssertEqual(SpecSourceFactsSection.whose(shown), String(localized: "An assistant said"))
        let kept = state.projectSession.projectSnapshot(of: SpecProject(title: "authors", created: Date())).sources.first
        XCTAssertEqual(kept?.authors[.medium], .assistant, "kept with the project as the assistant's")

        let source = state.analysisWorkspace.sources[0]
        state.analysisWorkspace.setFacts(SpecSourceFactsSection.facts(source.facts, .medium, .said("air")), of: source.id)
        XCTAssertEqual(state.analysisWorkspace.sources[0].factsBy[.medium], .person, "changed by the person: theirs")
        let mine = try XCTUnwrap(state.analysisWorkspace.sources[0].shownFacts.first { $0.name == .medium })
        XCTAssertEqual(SpecSourceFactsSection.whose(mine), String(localized: "You said"))
    }

    /// An assistant's run keeps its author: the runs list and the tools say
    /// so whenever it is read, not only while it is the one just made.
    func testARunAnAssistantMadeKeepsItsAuthor() throws {
        let request = AnalysisToolRequest(analysis: SpectrumAnalyses.fitLineProfile.id,
                                          inputs: [.init(identity: "vos:a.fits", name: "a.fits", checksum: "sha256:a")],
                                          band: .init(lower: 6550, upper: 6575, unit: "Angstrom"), parameters: [:], rerun: false)
        XCTAssertEqual(request.request.by, .assistant, "an analysis tool's call is an assistant's")
        let call = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { "20261112-160000-0001" }).call(for: request.request)
        let run = AnalysisRun(call: call, cacheKey: nil, startedAt: Date(), finishedAt: Date(), envelope: FixtureEngine.holding(call))
        XCTAssertEqual(SpecProject.Run(run).by, .assistant)
        XCTAssertEqual(AnalysisTools.Run(run, withSeries: false, record: nil).by, "assistant")
        let mine = AnalysisRequest(analysis: SpectrumAnalyses.fitLineProfile.id, inputs: request.inputs, band: request.band)
        XCTAssertEqual(mine.by, .person, "the person's Run is the person's")
    }

    // MARK: - The form, as the person works it (2026-11-14: an assistant does 100% of the UI)

    /// Choosing an analysis — the list folded to it, Other Analyses… opening
    /// it again — typing its values as the person types them, the Band row,
    /// a value given back to its default: each the control's own change, and
    /// the answer is the form, with what Run would send. It never runs.
    func testTheFormIsWorkedByAToolAsThePersonWorksIt() async throws {
        let state = try await opened(["a"])
        let model = state.analyses.inspector
        let baseline = SpectrumAnalyses.baseline
        var said = try await call(state, SetAnalysisFormTool.name, ["analysis": .string(baseline.id)])
        XCTAssertTrue(said.ok, said.text)
        XCTAssertEqual(model.chosen, baseline.id)
        XCTAssertFalse(model.listOpen, "the list folds to it, as a click on its row does")
        XCTAssertEqual(state.remoteAnalysis.detailPane, .analyses)

        said = try await call(state, SetAnalysisFormTool.name, ["listOpen": .bool(true)])
        XCTAssertTrue(model.listOpen, "Other Analyses…")
        XCTAssertEqual(said.body["listOpen"] as? Bool, true)

        said = try await call(state, SetAnalysisFormTool.name, ["values": .object(["exclude": .string("6555–6560"), "order": .int(2)])])
        XCTAssertTrue(said.ok, said.text)
        XCTAssertEqual(model.parameters(of: baseline.id)["exclude"], .array([.array([.double(6555), .double(6560)])]), "as typed")
        XCTAssertEqual(model.parameters(of: baseline.id)["order"], .int(2))
        let values = said.body["values"] as? [[String: Any]] ?? []
        XCTAssertEqual(values.first { $0["name"] as? String == "exclude" }?["state"] as? String, "set")
        XCTAssertEqual(values.first { $0["name"] as? String == "exclude" }?["shown"] as? String, "6555 – 6560 Å")
        let sends = said.body["call"] as? [String: Any]
        XCTAssertEqual(sends?["tool"] as? String, baseline.id, "what Run would send")
        XCTAssertNotNil((sends?["arguments"] as? [String: Any])?["exclude"])
        XCTAssertEqual(state.analyses.inspector.running.isWorking, false, "never runs")

        state.analysisWorkspace.display.band = 6552...6578
        said = try await call(state, SetAnalysisFormTool.name, ["band": .string("selected"), "values": .object(["order": .null])])
        XCTAssertTrue(model.usesBand(baseline), "This band")
        XCTAssertEqual(said.body["band"] as? String, "selected")
        XCTAssertNil(model.parameters(of: baseline.id)["order"], "null: back to its default")
        XCTAssertEqual((said.body["values"] as? [[String: Any]] ?? []).first { $0["name"] as? String == "order" }?["state"] as? String, "default")

        let unknown = try await call(state, SetAnalysisFormTool.name, ["values": .object(["shape": .string("voigt")])])
        XCTAssertFalse(unknown.ok, "not one of its values: refused, naming them")
        XCTAssertTrue(unknown.text.contains("order, exclude"), unknown.text)
        let noBand = try await call(state, SetAnalysisFormTool.name, ["analysis": .string(SpectrumAnalyses.fitLineProfile.id),
                                                                           "band": .string("whole")])
        XCTAssertFalse(noBand.ok, "a fit always runs on the band selected")
        // Remote Analysis's own tool, never Spec Viewer's: set_spec_view changes another screen (QA 81, 81-Z-1).
        XCTAssertTrue(noBand.text.contains("(set_analysis_view band)"), noBand.text)
        XCTAssertFalse(noBand.text.contains("set_spec_view"), noBand.text)
        let oneSource = try await call(state, SetAnalysisFormTool.name, ["analysis": .string(baseline.id),
                                                                              "sources": .array([.string("a.csv")])])
        XCTAssertTrue(oneSource.text.contains("set_analysis_view source selects it"), oneSource.text)
    }

    /// An analysis of one spectrum names where its `source` id is read: Remote
    /// Analysis's view, not Spec Viewer's (QA 81, 81-Z-1).
    func testAnAnalysisSaysWhereItsSourceIdIsRead() throws {
        let common = AnalysisTool.common(for: SpectrumAnalyses.baseline)
        guard case .object(let source)? = common["source"], case .string(let said)? = source["description"] else {
            return XCTFail("no source: \(common.keys.sorted())")
        }
        XCTAssertTrue(said.contains("get_analysis_view"), said)
        XCTAssertFalse(said.contains("get_spec_view"), said)
    }

    /// The sources of an analysis of several are ticked as the person ticks them.
    func testTheSourcesOfAnAnalysisOfSeveralAreTicked() async throws {
        let state = try await opened(["a", "b", "c"])
        let stack = SpectrumAnalyses.stackEpochs
        let said = try await call(state, SetAnalysisFormTool.name, ["analysis": .string(stack.id),
                                                                     "sources": .array([.string("c.csv"), .string("a.csv")])])
        XCTAssertTrue(said.ok, said.text)
        let open = AppState.openSources(of: .spectrum, in: state.analysisWorkspace)
        let ticked = state.analyses.inspector.sources(of: stack.id, among: open.map(\.id), upTo: stack.inputs.count.upperBound)
        XCTAssertEqual(ticked.compactMap { id in open.first { $0.id == id }?.url.lastPathComponent }, ["a.csv", "c.csv"], "in the list's order")
        XCTAssertEqual((said.body["sources"] as? [String])?.count, 2)
    }

    /// Change and Run Again: a run of the open project back in the form, its values and band as it ran.
    func testARunIsPutBackInTheFormAsChangeAndRunAgainDoes() async throws {
        let state = try await opened(["a"])
        let folder = try await AnalysisInspectorTests.openProject(state)
        defer { state.projectSession.closeProject(); try? FileManager.default.removeItem(at: folder) }
        let source = try XCTUnwrap(state.analysisWorkspace.selected)
        let baseline = SpectrumAnalyses.baseline
        let made = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { "20261114-200000-0abc" })
            .call(for: AnalysisRequest(analysis: baseline.id, inputs: [.init(identity: source.identity, name: "a.csv", choice: source.chosen)],
                                       parameters: ["order": .int(3), "exclude": .array([.array([.double(6560), .double(6565)])])],
                                       parametersUnit: "Angstrom"))
        try await state.projectSession.projects.keep(AnalysisRun(call: made, cacheKey: nil, startedAt: Date(), finishedAt: Date(),
                                                             envelope: FixtureEngine.holding(made)))
        let said = try await call(state, SetAnalysisFormTool.name, ["fromRun": .string("20261114-200000-0abc")])
        XCTAssertTrue(said.ok, said.text)
        let model = state.analyses.inspector
        XCTAssertEqual(model.chosen, baseline.id)
        XCTAssertEqual(model.parameters(of: baseline.id)["order"], .int(3))
        // Read back from its run.json, a whole number is a JSON integer: compared as the field shows it.
        XCTAssertEqual(AnalysisParameterField.text(model.parameters(of: baseline.id)["exclude"]), "6560 – 6565")
        XCTAssertEqual(said.body["missing"] as? [String], [])
        let unknown = try await call(state, SetAnalysisFormTool.name, ["fromRun": .string("20991231-000000-0000")])
        XCTAssertFalse(unknown.ok)
    }

    func testTheParityDocumentListsWhatThisPlanAdds() throws {
        let document = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/agent-ui-parity.md")
        let text = try String(contentsOf: document, encoding: .utf8)
        for tool in [CheckAnalysisTool.name, SetSpectrumFactsTool.name, SetAnalysisFormTool.name] {
            XCTAssertTrue(text.contains("`\(tool)`"), "docs/agent-ui-parity.md has no row for \(tool)")
        }
    }
}
