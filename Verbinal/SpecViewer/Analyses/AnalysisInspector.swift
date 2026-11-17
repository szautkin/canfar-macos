// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import SwiftUI
import VerbinalKit

/// Spec Viewer's Inspector (plan 55 2.6): the analyses, grouped by where they
/// run; the chosen one's form — the spectrum selected, the band selected,
/// each parameter — Run and Cancel, its result, and the open project's runs.
/// What it runs is what an assistant's tool would: the same request, the
/// same runner.
struct AnalysisInspector: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let resultPlace = "spec.analyses.result"

    var body: some View {
        let analyses = appState.analyses
        let model = analyses.inspector
        VStack(spacing: 0) {
            if let running = model.assistantRunning, let descriptor = analyses.runner.catalog[running] {
                assistantRun(descriptor, model)
            }
            inspector(analyses, model)
        }
    }

    /// An assistant's run, in sight however the form is scrolled: who, what,
    /// and the way to stop it.
    private func assistantRun(_ descriptor: AnalysisDescriptor, _ model: AnalysisInspectorModel) -> some View {
        HStack(spacing: 8) {
            Image.agentRobot.foregroundStyle(.tint).accessibilityHidden(true)
            ProgressView().controlSize(.small)
            Text(String(localized: "An assistant is running \(Analyses.said(descriptor.title))…"))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Cancel") { model.cancel() }
                .controlSize(.small)
                .pointable("spec.analyses.assistantRun.cancel")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.12))
    }

    /// The pane in three parts (plan 59 3.1, U6): it was one scroll of some
    /// 2000 pt in 700, and Run was below the fold.
    private func inspector(_ analyses: Analyses, _ model: AnalysisInspectorModel) -> some View {
        VStack(spacing: 0) {
            Picker("Part", selection: Bindable(model).part) {
                Text("Analysis").tag(AnalysisInspectorModel.Part.analysis)
                Text("Result").tag(AnalysisInspectorModel.Part.result)
                Text("Runs").tag(AnalysisInspectorModel.Part.runs)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .pointable("spec.analyses.part")
            Divider()
            switch model.part {
            case .analysis: analysisPart(analyses, model)
            case .result: resultPart(analyses, model)
            case .runs: runsPart(analyses, model)
            }
        }
    }

    /// The analyses, or the chosen one's row; its form; Run at the foot.
    @ViewBuilder
    private func analysisPart(_ analyses: Analyses, _ model: AnalysisInspectorModel) -> some View {
        let descriptor = model.chosen.flatMap { analyses.runner.catalog[$0] }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let descriptor, !model.listOpen {
                    chosenRow(descriptor, model)
                } else {
                    list(analyses, model)
                }
                if let descriptor {
                    Divider()
                    form(descriptor, analyses, model)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        if let descriptor {
            Divider()
            footer(descriptor, analyses, model)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.bar)
        }
    }

    /// The chosen analysis, folded to one row that opens the list again.
    private func chosenRow(_ descriptor: AnalysisDescriptor, _ model: AnalysisInspectorModel) -> some View {
        Button { model.listOpen = true } label: {
            HStack(spacing: 8) {
                ChoiceMark(chosen: true)
                Text(Analyses.said(descriptor.title)).fontWeight(.semibold)
                Spacer()
                Text("Other Analyses…").font(.caption).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(ChoiceRowStyle(chosen: true))
        .help("Choose another analysis")
        .pointable("spec.analyses.chosen")
    }

    @ViewBuilder
    private func resultPart(_ analyses: Analyses, _ model: AnalysisInspectorModel) -> some View {
        ScrollView {
            Group {
                if let run = model.shown, let descriptor = analyses.runner.catalog[run.analysis] {
                    AnalysisResultView(run: run, descriptor: descriptor)
                        .id(Self.resultPlace)
                } else {
                    Text("No result yet: run an analysis, or pick one of the project's runs.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func runsPart(_ analyses: Analyses, _ model: AnalysisInspectorModel) -> some View {
        ScrollView {
            Group {
                // Signed out with nothing to run here, the one line in the list is all (D15).
                if !appState.username.isEmpty || !analyses.runner.catalog.analyses(.native).isEmpty
                    || appState.projectSession.projects.open?.project.runs.isEmpty == false {
                    AnalysisRunsSection(model: model)
                } else {
                    Text("Runs are kept in a project, once you sign in to run analyses on CANFAR.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - The list

    @ViewBuilder
    private func list(_ analyses: Analyses, _ model: AnalysisInspectorModel) -> some View {
        let catalog = analyses.runner.catalog
        let native = catalog.analyses(.native)
        let canfar = catalog.analyses(.canfar)
        if model.chosen == nil, !native.isEmpty || (!appState.username.isEmpty && !canfar.isEmpty) {
            Text("Choose an analysis to set it up and run it.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        if !native.isEmpty {
            group("On This Mac", native, analyses, model)
        }
        if appState.username.isEmpty {
            // D15: one quiet line, nothing else of CANFAR, to someone signed out.
            HStack {
                Text("More analyses run on CANFAR.").foregroundStyle(.secondary)
                Button("Sign In") { appState.showLoginSheet = true }
                    .buttonStyle(.link)
                    .pointable("spec.analyses.signIn")
            }
            .font(.callout)
        } else if !canfar.isEmpty {
            group("On CANFAR", canfar, analyses, model)
        }
    }

    private func group(_ title: LocalizedStringKey, _ descriptors: [AnalysisDescriptor], _ analyses: Analyses,
                       _ model: AnalysisInspectorModel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(descriptors, id: \.id) { descriptor in
                row(descriptor, availability: analyses.availabilityNow(of: descriptor), chosen: model.chosen == descriptor.id) {
                    model.chosen = descriptor.id
                }
            }
        }
    }

    private func row(_ descriptor: AnalysisDescriptor, availability: AnalysisAvailability, chosen: Bool,
                     choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                ChoiceMark(chosen: chosen)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Analyses.said(descriptor.title)).fontWeight(chosen ? .semibold : .regular)
                    Text(Analyses.said(descriptor.summary)).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if case .blocked(let block) = availability {
                        Label(Self.said(block), systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .buttonStyle(ChoiceRowStyle(chosen: chosen))
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .pointableItem(Analyses.said(descriptor.title), whole: true) { choose() }
    }

    /// Why an analysis cannot run, in the person's words.
    static func said(_ block: AnalysisBlock) -> String {
        switch block {
        case .signedOut: String(localized: "Sign in to run it.")
        case .noComputeImage: String(localized: "Choose a compute image first: Get Ready for Analyses.")
        case .needs(let packages): String(localized: "The compute image needs \(packages.joined(separator: ", ")).")
        case .knownAnswerWrong: String(localized: "Its own known answer came out wrong on this compute image: Get Ready to check again, or choose another image.")
        case .noRunner(let image): String(localized: "Your compute session runs \(image), on which Verbinal's runner does not answer: choose an image with it in Settings ▸ AI Compute, then stop the session.")
        case .noEngine: String(localized: "This build cannot run it.")
        }
    }

    // MARK: - The form

    @ViewBuilder
    private func form(_ descriptor: AnalysisDescriptor, _ analyses: Analyses, _ model: AnalysisInspectorModel) -> some View {
        let viewer = appState.analysisWorkspace
        let problems = model.problems(of: descriptor)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(Analyses.said(descriptor.title)).font(.headline)
                    Spacer()
                    if descriptor.engine.kind == .canfar {
                        Button { model.showCode(descriptor.id) } label: {
                            Label("Show Code", systemImage: "chevron.left.forwardslash.chevron.right")
                        }
                        .controlSize(.small)
                        .help("The recipe as it runs, read-only; a run's request, and the run as Python")
                        .pointable("spec.analyses.showCode")
                    }
                }
                Text(Analyses.said(descriptor.method)).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            sourcesRow(descriptor, viewer, model)
            if descriptor.inputs.band != .none { bandRow(descriptor, viewer) }
            ForEach(descriptor.parameters, id: \.name) { parameter in
                // In the unit shown, km/s too: the run's setup converts (plan 68 D2).
                AnalysisParameterField(parameter: parameter, unit: viewer.shownSpectralUnit,
                                       value: Binding(get: { model.value(of: parameter, in: descriptor.id) },
                                                      set: {
                                                          model.follow(viewer.shownSpectralUnit)
                                                          model.set($0, for: parameter, in: descriptor.id)
                                                      }),
                                       problem: problems[parameter.name],
                                       suggestion: model.isSuggested(parameter, in: descriptor.id)
                                           ? Self.suggestionSaid(parameter, run: model.suggestedRun(parameter, in: descriptor.id)) : nil,
                                       revision: model.suggestionRevision)
            }
        }
        // A band selected, the count, the marks or the project's runs changed: the suggestion follows.
        .task(id: Self.suggestionKey(descriptor, viewer, model, projects: appState.projectSession.projects, marks: marks)) {
            Self.suggest(descriptor, viewer, model, marks: marks)
            await Self.suggestFromRuns(descriptor, viewer, model, projects: appState.projectSession.projects)
        }
        // The unit shown changed: what was typed follows it, as the band does (plan 68 T7).
        .onChange(of: viewer.shownSpectralUnit, initial: true) { _, unit in model.follow(unit) }
    }

    /// The selected spectrum's marks, which a baseline's windows are suggested from.
    private var marks: [Mark] {
        appState.analysisWorkspace.markTarget.map { appState.marks.marks(on: $0) } ?? []
    }

    /// Where a suggested value came from, under its field.
    static func suggestionSaid(_ parameter: AnalysisParameter, run: String?) -> String {
        switch parameter.suggested {
        case .fromRun(let analysis, _, _)?:
            let title = AnalysisCatalog.standard[analysis].map { Analyses.said($0.title) } ?? analysis
            return String(localized: "From \(title), run \(run ?? "—"): type another to use it instead.")
        case .bandMarks?:
            return String(localized: "From the band marks on the spectrum: type others to leave out other channels.")
        case .bandPeaks?, nil:
            return String(localized: "From the band's strongest peaks: type others to start elsewhere.")
        }
    }

    /// The form's foot, always in sight: Run, what it lacks, where a run is,
    /// and the last failure (plan 59 3.1).
    @ViewBuilder
    private func footer(_ descriptor: AnalysisDescriptor, _ analyses: Analyses, _ model: AnalysisInspectorModel) -> some View {
        let viewer = appState.analysisWorkspace
        let availability = analyses.availabilityNow(of: descriptor)
        let problems = model.problems(of: descriptor)
        let cautions = model.cautions(of: Self.setup(descriptor, appState))
        VStack(alignment: .leading, spacing: 8) {
            // What can be known before the run, with what can be done about it, in sight with Run (plan 59 M2).
            if !cautions.isEmpty {
                ScrollView {
                    AnalysisNotesBlock(notes: cautions.enumerated().map { index, caution in
                        .init(id: "\(index).\(caution.code).\(caution.source ?? "")", text: Analyses.said(caution, analysis: descriptor.id),
                              remedies: caution.remedies)
                    }, analysis: descriptor.id, place: "spec.analyses.caution") { remedy in
                        if AnalysisRemedies.apply(remedy, to: descriptor, in: appState) { run(descriptor) }
                    }
                }
                .frame(maxHeight: cautions.count > 2 ? 200 : nil)
                .fixedSize(horizontal: false, vertical: cautions.count <= 2)
            }
            let refused = Self.refused(descriptor, appState)
            runRow(descriptor, availability: availability,
                   ready: Self.missing(descriptor, viewer, model, problems, projects: appState.projectSession.projects) == nil && refused == nil, model)
            if let missing = Self.missing(descriptor, viewer, model, problems, projects: appState.projectSession.projects) ?? refused {
                Text(missing).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .pointable("spec.analyses.refused")
            }
            // Plan 67 D3: Run waits for a project; making one is here, opening one is the project menu's.
            if appState.projectSession.projects.open == nil, viewer.selected != nil {
                Button("New Project…") { appState.remoteAnalysis.newProjectPresented = true }
                    .controlSize(.small)
                    .pointable("spec.analyses.newProject", opens: "New Project")
            }
            switch model.running {
            case .working:
                // Where it is, and for how long (plan 59 2.5, U7).
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text(model.step.map(AnalysisInspectorModel.said) ?? String(localized: "Running…"))
                        if let since = model.runSince {
                            Text(Self.elapsed(since, context.date)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
                .font(.callout)
                .pointable("spec.analyses.progress")
            default:
                EmptyView()
            }
            // The last failure stays in sight until it runs again (plan 59 2.6, U7).
            if let failure = model.lastFailure, failure.analysis == descriptor.id, !model.running.isWorking {
                VStack(alignment: .leading, spacing: 4) {
                    InlineErrorLabel(message: failure.problem.message, retry: failure.problem.retry ? { run(descriptor) } : nil)
                    if let details = failure.details, !details.isEmpty {
                        DisclosureGroup("Details") {
                            ScrollView {
                                Text(details).font(.caption.monospaced()).textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(maxHeight: 160)
                        }
                        .font(.caption)
                        .pointable("spec.analyses.failure.details")
                    }
                }
            }
        }
    }

    /// What it runs on (plan 55 2.10): the spectrum selected, for an
    /// analysis of one; else the open sources of its kind, ticked — the
    /// first ones, as many as it takes, until the person ticks others.
    @ViewBuilder
    private func sourcesRow(_ descriptor: AnalysisDescriptor, _ viewer: SpecViewerModel, _ model: AnalysisInspectorModel) -> some View {
        let inputs = descriptor.inputs
        if inputs.data == .spectrum, inputs.count.upperBound == 1 {
            LabeledContent("Spectrum") {
                Text(viewer.selected?.title ?? String(localized: "Open a spectrum first.")).lineLimit(1)
            }
        } else {
            let open = AppState.openSources(of: inputs.data, in: viewer)
            let ids = open.map(\.id)
            let chosen = model.sources(of: descriptor.id, among: ids, upTo: inputs.count.upperBound)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(Self.sourcesTitle(inputs.data)).font(.callout)
                    Spacer()
                    Text(Self.takes(inputs)).font(.caption).foregroundStyle(.secondary)
                }
                if open.isEmpty {
                    Text(Self.openFirst(inputs.data)).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(open) { source in
                    Toggle(isOn: Binding(
                        get: { chosen.contains(source.id) },
                        set: { model.tick(source.id, $0, in: descriptor.id, among: ids, upTo: inputs.count.upperBound) })) {
                        // Its title and, as in the list, what tells it from the
                        // others: two epochs of one star are not "Betelgeuse" twice.
                        VStack(alignment: .leading, spacing: 0) {
                            Text(source.title).lineLimit(1)
                            if !source.detail.isEmpty {
                                Text(source.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                    .toggleStyle(.checkbox)
                    .help(source.url.lastPathComponent)
                    .pointable("spec.analyses.source.\(source.id.uuidString.prefix(8))")
                }
            }
        }
    }

    static func sourcesTitle(_ kind: AnalysisDescriptor.DataKind) -> String {
        switch kind {
        case .spectrum: String(localized: "Spectra")
        case .image: String(localized: "Images")
        case .photometry: String(localized: "Photometry")
        }
    }

    /// "Takes 2 to 50", "Takes 1".
    static func takes(_ inputs: AnalysisDescriptor.Inputs) -> String {
        let count = inputs.count
        return count.lowerBound == count.upperBound ? String(localized: "Takes \(count.lowerBound)")
            : String(localized: "Takes \(count.lowerBound) to \(count.upperBound)")
    }

    static func openFirst(_ kind: AnalysisDescriptor.DataKind) -> String {
        switch kind {
        case .spectrum: String(localized: "Open the spectra first: Open… below the sources.")
        case .image: String(localized: "Open an image first: Open… below the sources, or from Research or Storage.")
        case .photometry: String(localized: "Open a photometry table first: a CSV or ECSV with a band column, its wavelength, flux and σ.")
        }
    }

    /// The band row decides (plan 59 2.8, U5, A9): an analysis that needs a
    /// band runs on the one selected; one that may take one runs on the whole
    /// spectrum until the person chooses "This band" — a band left selected
    /// does not narrow it without a word (the caution above Run says it).
    @ViewBuilder
    private func bandRow(_ descriptor: AnalysisDescriptor, _ viewer: SpecViewerModel) -> some View {
        let model = appState.analyses.inspector
        let selected = viewer.display.band.flatMap { band in viewer.shownSpectralUnit.map { (band, $0) } }
        let selectButton = Button("Select Band") { viewer.plotTool = .band }
            .controlSize(.small)
            .help("Drag over the plot to select the band, or ⌘-drag with any tool")
            .pointable("spec.analyses.selectBand")
        if descriptor.inputs.band == .required {
            LabeledContent("Band") {
                if let (band, unit) = selected {
                    Text("\(NumberText.said(band.lowerBound))–\(NumberText.said(band.upperBound)) \(unit.label)")
                } else {
                    HStack(spacing: 6) {
                        Text("Needed").foregroundStyle(.secondary)
                        selectButton
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Picker("Band", selection: Binding(get: { model.usesBand(descriptor) && selected != nil },
                                                  set: { model.setUsesBand($0, in: descriptor.id) })) {
                    Text("The whole spectrum").tag(false)
                    Text("This band").tag(true)
                }
                .pickerStyle(.segmented)
                .disabled(selected == nil && !model.usesBand(descriptor))
                .help(selected == nil ? String(localized: "Select a band on the plot to run on it alone") : "")
                .pointable("spec.analyses.bandChoice")
                if let (band, unit) = selected {
                    Text("Selected: \(NumberText.said(band.lowerBound))–\(NumberText.said(band.upperBound)) \(unit.label)")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    selectButton
                }
            }
        }
    }

    private func runRow(_ descriptor: AnalysisDescriptor, availability: AnalysisAvailability, ready: Bool,
                        _ model: AnalysisInspectorModel) -> some View {
        HStack(spacing: 10) {
            if model.assistantRunning != nil {
                // The banner says who is running it, and holds its Cancel.
            } else if model.running.isWorking {
                Button("Cancel") { model.cancel() }
                    .pointable("spec.analyses.cancel")
            } else {
                Button("Run") { run(descriptor) }
                    .buttonStyle(.borderedProminent)
                    .disabled(!ready || availability != .ready)
                    .pointable("spec.analyses.run")
            }
            if descriptor.engine.kind == .canfar {
                // The image the session runs while there is one — it keeps what it
                // started with — else the one it will start with (found live, 2026-11-09).
                let image = appState.analysisImageNow
                Text(String(localized: "On your compute session (\(GetReadySheet.shortName(image))); usually \(descriptor.usualSeconds.lowerBound)–\(descriptor.usualSeconds.upperBound) s once it is up, about 1–2 min more to start it."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    // Not yet asked since launch: ask once, quietly, as Remote Compute does.
                    .task(id: descriptor.id) {
                        if appState.remoteComputeModel.snapshot == nil { await appState.remoteComputeModel.refresh(quiet: true) }
                    }
            }
            if case .blocked(let block) = availability, block != .signedOut {
                Button("Get Ready…") { appState.remoteAnalysis.getReadyPresented = true }
                    .controlSize(.small)
                    .pointable("spec.analyses.getReady", opens: "Get Ready for Analyses")
            }
        }
    }

    /// "0:42", "1:05": the time a run has taken so far.
    static func elapsed(_ since: Date, _ now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(since)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// What the form still lacks, said; nil when it can run.
    static func missing(_ descriptor: AnalysisDescriptor, _ viewer: SpecViewerModel, _ model: AnalysisInspectorModel,
                        _ problems: [String: AnalysisParameter.Problem], projects: SpecProjectStore) -> String? {
        let inputs = descriptor.inputs
        if inputs.data == .spectrum, inputs.count.upperBound == 1 {
            if viewer.selected == nil { return String(localized: "Open a spectrum to run it on.") }
        } else {
            let ids = AppState.openSources(of: inputs.data, in: viewer).map(\.id)
            let chosen = model.sources(of: descriptor.id, among: ids, upTo: inputs.count.upperBound)
            if !inputs.count.contains(chosen.count) {
                return String(localized: "Tick the sources to run it on: \(Self.takes(inputs).lowercased()).")
            }
        }
        // A run is kept in a project, and none is made for it (plan 67 D3): Run waits for one.
        if projects.open == nil { return String(localized: "Create or open a project to keep this run in.") }
        if descriptor.inputs.band == .required, viewer.display.band == nil {
            return String(localized: "Select the band to work in: drag with Select Band, or ⌘-drag.")
        }
        if !problems.isEmpty { return String(localized: "Some values are not ones it takes: see above.") }
        return nil
    }

    // MARK: - Run

    /// What the form sets up (plan 59 0.1): the spectrum selected, or the
    /// sources ticked; the band selected; the values set — typed, never as a
    /// tool's arguments.
    static func setup(_ descriptor: AnalysisDescriptor, _ state: AppState) -> AnalysisSetup {
        let viewer = state.analysisWorkspace
        let model = state.analyses.inspector
        let inputs = descriptor.inputs
        let open = AppState.openSources(of: inputs.data, in: viewer)
        let sources: [AppState.OpenSource]
        if inputs.data == .spectrum, inputs.count.upperBound == 1 {
            sources = open.filter { $0.id == viewer.selected?.id }
        } else {
            sources = model.sources(of: descriptor.id, among: open.map(\.id), upTo: inputs.count.upperBound)
                .compactMap { id in open.first { $0.id == id } }
        }
        // Typed in the unit shown, set up in the unit runs are (plan 68 D2): the tools' one rule.
        return AnalysisSetup(descriptor: descriptor, sources: sources,
                             band: model.usesBand(descriptor) ? viewer.selectedBand : nil,
                             parameters: AnalysisSetup.inRunUnit(model.parameters(of: descriptor.id, in: viewer.shownSpectralUnit),
                                                                 of: descriptor, viewer: viewer),
                             selected: viewer.selectedBand, parametersUnit: viewer.runSpectralUnit?.machine)
    }

    /// Pressed, Run always runs (the person, 2026-11-10: it showed an earlier
    /// result instead, and looked as if nothing happened); earlier runs are
    /// in the runs table. An assistant's call may reuse one.
    static let runsAgain = true

    /// What Run sends, or why it cannot, said as the form says it: what the
    /// form lacks, else the core's refusal.
    static func request(_ descriptor: AnalysisDescriptor, _ state: AppState) async throws -> AnalysisRequest {
        let model = state.analyses.inspector
        if let missing = missing(descriptor, state.analysisWorkspace, model, model.problems(of: descriptor), projects: state.projectSession.projects) ?? refused(descriptor, state) {
            throw Problem(.refused, missing, retry: false)
        }
        return try await state.analysisRequest(setup(descriptor, state))
    }

    /// Why the run, as the form sets it up, can find nothing (plan 65), in
    /// the person's words; nil when it can run.
    static func refused(_ descriptor: AnalysisDescriptor, _ state: AppState) -> String? {
        state.analyses.inspector.refusals(of: setup(descriptor, state)).first.map { Analyses.said($0, analysis: descriptor.id) }
    }

    private func run(_ descriptor: AnalysisDescriptor) { Self.run(descriptor, in: appState) }

    /// Run, as pressed: the form's request, run again even when kept.
    static func run(_ descriptor: AnalysisDescriptor, in state: AppState) {
        state.analyses.inspector.start {
            let request = try await Self.request(descriptor, state)
            return try await state.analyses.run(request, rerun: Self.runsAgain)
        }
    }
}
