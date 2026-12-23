// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// Get Ready for Analyses (plan 55 D16): the whole path on one page, in
/// three numbered steps. Verbinal suggests the images that have what the
/// analyses need, the person chooses — their own is always listed, with
/// what it lacks — readiness is said before and after the check, and one
/// button gets ready. The image chosen here is the one of Settings ▸ AI
/// Compute: a second face of that setting, not a copy.
struct GetReadySheet: View {
    @Environment(AppState.self) private var appState
    let close: () -> Void
    /// Where the suggestions come from: Image Discovery's lists, unless given.
    var suggest: (@MainActor () async -> [AnalysisImageSuggestion])?

    @State private var suggestions: Phase<[AnalysisImageSuggestion]> = .idle
    @State private var gettingReady: Phase<ComputeEnvReport> = .idle

    /// The images listed under the person's own, before the list scrolls:
    /// every step stays in sight however many images there are.
    static let imageListHeight: CGFloat = 176
    /// A row's height in the list, its name and its line, with the gap after.
    static let imageRowHeight: CGFloat = 44
    /// The list's height for `rows` images: their room, up to `imageListHeight`.
    static func imageListHeight(rows: Int) -> CGFloat {
        min(CGFloat(rows) * imageRowHeight + 16, imageListHeight)
    }

    var body: some View {
        let config = appState.remoteCompute.current
        // Readiness is the image analyses run on now: the session's while one runs.
        let imageNow = appState.analysisImageNow
        VStack(alignment: .leading, spacing: 16) {
            Text("Get Ready for Analyses").font(.title2.weight(.semibold))
            // The steps scroll, Done stays: the sheet's height is fixed, and a
            // step that grew cut the last line short (seen live, 2026-11-10);
            // in French, more so.
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    step(1, "Image") { imageStep(current: config.isConfigured ? config.image : nil) }
                    Divider()
                    // Until the session is read, which image readiness is about is not known.
                    if appState.analysisImageKnown {
                        step(2, "Readiness") { readinessStep(image: config.isConfigured ? imageNow : nil) }
                        Divider()
                        step(3, "Get Ready") { getReadyStep(config) }
                    } else {
                        step(2, "Readiness") { ComputeAnalysesSection.lookingAtSession }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 12)
            }
            HStack {
                Spacer()
                Button("Done", action: close)
                    .keyboardShortcut(.cancelAction)
                    .pointable("getReady.done")
            }
        }
        .padding(20)
        .frame(minWidth: 580, idealWidth: 640, minHeight: 720, idealHeight: 760)
        .task { await loadSuggestions() }
        // Which image the session runs now: readiness is about it, and a drift is said.
        .task { await appState.remoteComputeModel.refresh(quiet: true) }
    }

    private func step(_ number: Int, _ title: LocalizedStringKey, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline)
                content()
            }
        }
    }

    // MARK: - 1 Image

    @ViewBuilder
    private func imageStep(current: String?) -> some View {
        switch suggestions {
        case .idle, .working(_, nil):
            ProgressView().controlSize(.small)
        case .failed(let problem, nil):
            InlineErrorLabel(message: problem.message) { Task { await loadSuggestions() } }
        case .ready(let found), .working(_, let found?), .failed(_, let found?):
            if found.isEmpty {
                Text("No image is chosen, and Image Discovery has looked inside none: choose one in Settings ▸ AI Compute.")
                    .foregroundStyle(.secondary)
            }
            let groups = AnalysisImageSuggestion.groups(found)
            // The person's own first, always in sight; then those used before;
            // the suggestions under them scroll.
            ForEach(groups.yours, id: \.image) { suggestion in
                imageRow(suggestion, chosen: suggestion.image == current)
            }
            if let current, let drift = ComputeImageHistory.drift(running: appState.remoteComputeModel.liveImage, chosen: current) {
                Text(drift).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            // What the session runs now, and whether Verbinal's runner answers on it (plan 62).
            if let said = appState.remoteComputeModel.snapshot?.runnerSaid {
                ComputeRunnerLine(runner: appState.remoteComputeModel.runner, said: said)
            }
            if !groups.usedBefore.isEmpty {
                Text("Used before").font(.caption).foregroundStyle(.secondary)
                ForEach(groups.usedBefore, id: \.image) { suggestion in
                    imageRow(suggestion, chosen: suggestion.image == current)
                }
            }
            let others = groups.suggested
            if !others.isEmpty {
                Text(String(localized: "Suggested: \(others.count) images, those with everything first"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(others, id: \.image) { suggestion in
                            imageRow(suggestion, chosen: suggestion.image == current)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: Self.imageListHeight(rows: others.count))
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
                .accessibilityLabel(Text("Suggested images"))
            }
        }
        Button("Choose Another Image…") { appState.requestSettings(.open, section: .aiCompute) }
            .buttonStyle(.link)
            .help("Settings ▸ AI Compute, where the compute image is chosen")
            .pointable("getReady.chooseImage")
        Text("The image is your choice: the analyses run on it, with your allocation.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func imageRow(_ suggestion: AnalysisImageSuggestion, chosen: Bool) -> some View {
        Button {
            choose(suggestion.image)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                ChoiceMark(chosen: chosen)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.shortName(suggestion.image) + (suggestion.isCurrent ? " " + String(localized: "(yours, now)") : ""))
                        .fontWeight(chosen ? .semibold : .regular)
                    Text(Self.said(suggestion, checked: checkedReport(of: suggestion.image), stale: staleness(of: suggestion.image)))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(gettingReady.isWorking)
        .help(suggestion.image)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .pointableItem(Self.shortName(suggestion.image)) { choose(suggestion.image) }
    }

    /// What is known of a suggestion, in a line: a check on the session
    /// over its package list, which cannot see whether anything imports.
    static func said(_ suggestion: AnalysisImageSuggestion, checked: ComputeEnvReport? = nil,
                     stale: ComputeEnvironment.Staleness? = nil) -> String {
        // A check that no longer holds says so, as the CANFAR chip does.
        if checked != nil, let stale {
            return String(localized: "Checked, but \(ComputeAnalysesSection.said(stale)): the next analysis checks again")
        }
        guard let report = checked ?? suggestion.report else {
            return String(localized: "Not looked inside yet: Image Discovery can list its packages")
        }
        let wrong = report.knownAnswers.filter(\.isWrong).map(\.name)
        if report.lacking == 0, wrong.isEmpty {
            if checked != nil { return String(localized: "Checked on the session · has everything") }
            return suggestion.isRecommended ? String(localized: "Recommended · has everything") : String(localized: "Has everything")
        }
        let missing = report.requirements.filter { $0.status == .missing }.map(\.name)
        let old = report.requirements.filter { $0.status == .tooOld }.map(\.name)
        var parts: [String] = []
        if !missing.isEmpty { parts.append(String(localized: "missing \(missing.joined(separator: ", "))")) }
        if !old.isEmpty { parts.append(String(localized: "too old: \(old.joined(separator: ", "))")) }
        let broken = report.requirements.filter { $0.status == .broken }.map(\.name)
        if !broken.isEmpty { parts.append(String(localized: "does not import: \(broken.joined(separator: ", "))")) }
        if !wrong.isEmpty { parts.append(String(localized: "known answer wrong: \(wrong.joined(separator: ", "))")) }
        return parts.joined(separator: " · ")
    }

    static func shortName(_ image: String) -> String { ComputeImageHistory.shortName(image) }

    private func choose(_ image: String) {
        guard image != appState.remoteCompute.current.image else { return }
        appState.aiComputeSettings.setImage(image)
        gettingReady = .idle
    }

    // MARK: - 2 Readiness

    @ViewBuilder
    private func readinessStep(image: String?) -> some View {
        if let image, image != appState.remoteCompute.current.image {
            Text(ComputeAnalysesSection.aboutNow(image)).font(.caption).foregroundStyle(.secondary)
        }
        if let image {
            let (report, checked) = readiness(of: image)
            if let report {
                Text(checked ? String(localized: "Checked on the session, \(ComputeAnalysesSection.when(report.verifiedAt))")
                         : String(localized: "From the image's package list"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if checked, let why = staleness(of: image) {
                    Text(String(localized: "Checked \(ComputeAnalysesSection.when(report.verifiedAt)), but \(ComputeAnalysesSection.said(why)): Check Again, or the next analysis checks it."))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                FlowLayout(spacing: 10) {
                    ForEach(report.requirements, id: \.name) { requirement in
                        Label("\(requirement.name) \(requirement.version ?? "")", systemImage: requirement.isUsable ? "checkmark" : "xmark")
                            .foregroundStyle(requirement.isUsable ? Color.primary : Color.orange)
                            .help(ComputeAnalysesSection.said(requirement))
                    }
                }
                analysesLine(report)
            } else {
                Text("Nothing is known of this image yet: Get Ready checks it on your session.")
                    .foregroundStyle(.secondary)
            }
        } else {
            Text("Choose an image first.").foregroundStyle(.secondary)
        }
        Text("The analyses on this Mac need none of this.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func analysesLine(_ report: ComputeEnvReport) -> some View {
        let canfar = appState.analyses.runner.catalog.analyses(.canfar)
        let blocked = canfar.compactMap { descriptor -> String? in
            let title = Analyses.said(descriptor.title)
            switch report.block(of: descriptor) {
            case .needs(let lacking): return String(localized: "\(title) needs \(lacking.joined(separator: ", "))")
            case .knownAnswerWrong: return String(localized: "known answer wrong: \(title)")
            default: return nil
            }
        }
        Text(String(localized: "Analyses: \(canfar.count - blocked.count) of \(canfar.count) ready."))
        ForEach(blocked, id: \.self) { Text($0).font(.callout).foregroundStyle(.secondary) }
    }

    /// Why the session check of `image` no longer holds, when it does not.
    private func staleness(of image: String) -> ComputeEnvironment.Staleness? {
        let analyses = appState.analyses
        if case .stale(_, let why) = analyses.environment.state(of: image, manifest: analyses.canfar.deployer?.manifestHash) {
            return why
        }
        return nil
    }

    /// The session check's report of `image`, when there is one.
    private func checkedReport(of image: String) -> ComputeEnvReport? {
        let analyses = appState.analyses
        return ComputeAnalysesSection.report(of: analyses.environment.state(of: image, manifest: analyses.canfar.deployer?.manifestHash))
    }

    /// The check's report when there is one for `image`, else its package list's.
    private func readiness(of image: String) -> (ComputeEnvReport?, checked: Bool) {
        if let report = checkedReport(of: image) { return (report, report.source == .session) }
        return (suggestions.value?.first { $0.image == image }?.report, false)
    }

    // MARK: - 3 Get Ready

    /// Step 3 says where the image stands — checked or not, ready or what it
    /// lacks — and what comes next, with the button for it.
    @ViewBuilder
    private func getReadyStep(_ config: RemoteComputeService.Configuration) -> some View {
        let analyses = appState.analyses
        let live = appState.remoteComputeModel.liveImage
        let state = analyses.environment.state(of: appState.analysisImageNow, manifest: analyses.canfar.deployer?.manifestHash)
        // With no runner answering nothing is ready, whatever the check said.
        let silent = appState.remoteComputeModel.runner == .silent ? appState.remoteComputeModel.snapshot?.runnerSaid : nil
        let ready = silent == nil ? Self.readyAnalyses(state, catalog: analyses.runner.catalog) : []
        HStack(spacing: 12) {
            if ready.isEmpty {
                getReadyButton(config, state, title: "Get Ready").buttonStyle(.borderedProminent)
            } else {
                Button("Go to Analyses") { goToAnalyses(ready) }
                    .buttonStyle(.borderedProminent)
                    .pointable("getReady.goToAnalyses")
                getReadyButton(config, state, title: "Check Again")
            }
            if let live {
                Text(String(localized: "Checks on your compute session, which runs \(Self.shortName(live)) now."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if config.isConfigured {
                Text(String(localized: "Uses your compute session (\(Self.shortName(config.image)), \(config.cores) cores, \(config.ram) GB), starting it when it is stopped: about 1–2 min."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        switch gettingReady {
        case .working:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Starting or reusing the session, then checking each package and testing its known answer…")
            }
            .font(.callout)
        case .failed(let problem, _):
            InlineErrorLabel(message: problem.message, retry: problem.retry ? { getReady() } : nil)
        default:
            if let silent {
                Label(silent, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            } else {
                standing(state, ready: ready)
            }
        }
    }

    private func getReadyButton(_ config: RemoteComputeService.Configuration, _ state: ComputeEnvironment.State,
                                title: LocalizedStringKey) -> some View {
        Button(title) { getReady() }
            .disabled(!config.isConfigured || appState.username.isEmpty || gettingReady.isWorking || state == .checking)
            .pointable("getReady.go")
    }

    /// Where the image stands, and the next step.
    @ViewBuilder
    private func standing(_ state: ComputeEnvironment.State, ready: [AnalysisDescriptor]) -> some View {
        switch state {
        case .verified(let report), .stale(let report, _):
            let blocked = report.blocked(appState.analyses.runner.catalog.analyses(.canfar))
            VStack(alignment: .leading, spacing: 4) {
                Label(String(localized: "Checked \(report.requirements.filter(\.isUsable).count) of \(report.requirements.count) packages"), systemImage: "checkmark.circle")
                Label(String(localized: "Tested \(report.knownAnswersPassed) of \(report.knownAnswers.count) known answers"),
                      systemImage: report.knownAnswersPassed == report.knownAnswers.count ? "checkmark.circle" : "exclamationmark.triangle")
                if case .stale(_, let why) = state {
                    Text(String(localized: "Checked \(ComputeAnalysesSection.when(report.verifiedAt)), but \(ComputeAnalysesSection.said(why)): Check Again, or the next analysis checks it."))
                        .foregroundStyle(.orange)
                } else if ready.isEmpty {
                    Text(String(localized: "Still blocked: \(ComputeAnalysesSection.blockedSaid(blocked)). Choose another image, above."))
                        .foregroundStyle(.orange)
                } else {
                    Text(String(localized: "Ready — verified \(ComputeAnalysesSection.when(report.verifiedAt))")).fontWeight(.semibold)
                    if blocked.analyses > 0 {
                        Text(String(localized: "Blocked here: \(ComputeAnalysesSection.blockedSaid(blocked))."))
                            .foregroundStyle(.orange)
                    }
                    Text(Self.next(Self.nextStep(appState.analysisWorkspace, ready: ready)))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.callout)
        case .unverified:
            Text("Not checked yet: Get Ready checks every package on your session and tests its known answer.")
                .font(.callout)
                .foregroundStyle(.secondary)
        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Checking on your compute session…")
            }
            .font(.callout)
        }
    }

    /// The CANFAR analyses a report that holds lets run.
    static func readyAnalyses(_ state: ComputeEnvironment.State, catalog: AnalysisCatalog) -> [AnalysisDescriptor] {
        guard case .verified(let report) = state else { return [] }
        return catalog.analyses(.canfar).filter { report.block(of: $0) == nil }
    }

    /// What the person does next, once the image is ready.
    enum NextStep: Equatable {
        case openSpectrum
        case selectBand
        /// Run it, on the band selected or, with none, on the whole spectrum.
        case run(String, onBand: Bool)
    }

    static func nextStep(_ viewer: SpecViewerModel, ready: [AnalysisDescriptor]) -> NextStep {
        // An image or a photometry table is selected without being `selected`: what is open can still feed one.
        let fed = ready.filter { AppState.openSources(of: $0.inputs.data, in: viewer).count >= $0.inputs.count.lowerBound }
        guard viewer.selected != nil || !fed.isEmpty else { return .openSpectrum }
        let banded = viewer.display.band != nil
        // One that what is open can feed — Stack epochs takes two spectra or
        // more — and, with no band, one that needs none can run now.
        let candidates = fed.isEmpty ? ready : fed
        let analysis = banded ? candidates.first : (candidates.first { $0.inputs.band != .required } ?? candidates.first)
        if analysis?.inputs.band == .required, !banded { return .selectBand }
        return .run(analysis.map { Analyses.said($0.title) } ?? "", onBand: banded)
    }

    static func next(_ step: NextStep) -> String {
        switch step {
        case .openSpectrum:
            String(localized: "Next: open a spectrum — from Search, Research, Storage or a file — select a band around a line, then run an analysis from Analyses.")
        case .selectBand:
            String(localized: "Next: select a band around a line (⌘-drag, or Select Band), then run an analysis from Analyses.")
        case .run(let title, true):
            String(localized: "Next: run \(title) from Analyses, on the band selected.")
        case .run(let title, false):
            String(localized: "Next: run \(title) from Analyses, on the whole spectrum or a band of it.")
        }
    }

    /// Closes the sheet on Remote Analysis's Analyses, a ready analysis chosen.
    private func goToAnalyses(_ ready: [AnalysisDescriptor]) {
        let inspector = appState.analyses.inspector
        if inspector.chosen.flatMap({ id in ready.first { $0.id == id } }) == nil {
            inspector.chosen = ready.first?.id
        }
        appState.remoteAnalysis.detailPane = .analyses
        appState.navigateTo(.remoteAnalysis)
        close()
    }

    // MARK: - Work

    private func loadSuggestions() async {
        let attempt = suggestions.begin()
        let found: [AnalysisImageSuggestion]
        if let suggest { found = await suggest() } else { found = await appState.analysisImageSuggestions().images }
        _ = suggestions.finish(attempt, with: .success(found))
    }

    private func getReady() {
        let attempt = gettingReady.begin()
        let canfar = appState.analyses.canfar
        Task {
            _ = gettingReady.finish(attempt, with: await canfar.verified())
        }
    }
}
