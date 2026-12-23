// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

// Per-tab section views for ObservationDetailViewer. Each is a self-
// contained block of metadata cards. The sections render whatever data
// is available — row-only data renders immediately, CAOM2-only data
// renders when the async load completes.

// MARK: - Shared building blocks

/// A titled, material-backed card. The standard layout unit for grouping
/// related fields (Target / Telescope / Proposal / …).
struct DetailCard<Content: View>: View {
    private let title: Text
    private let symbol: String
    private let content: () -> Content

    init(title: LocalizedStringKey, symbol: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = Text(title)
        self.symbol = symbol
        self.content = content
    }

    /// A title built from the record's own words: neither looked up nor read
    /// as Markdown.
    init(verbatimTitle: String, symbol: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = Text(verbatim: verbatimTitle)
        self.symbol = symbol
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                title
                    .font(.subheadline.weight(.semibold))
            }
            VStack(alignment: .leading, spacing: 4) {
                content()
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}

/// A right-aligned label / left-aligned value row. Renders nothing when
/// `value` is empty so cards naturally collapse around present fields.
struct DetailRow: View {
    private let label: Text
    private let value: String
    private let monospaced: Bool

    init(label: LocalizedStringKey, value: String, monospaced: Bool = false) {
        self.label = Text(label)
        self.value = value
        self.monospaced = monospaced
    }

    /// A label that is data, such as a column's name.
    init(verbatimLabel: String, value: String, monospaced: Bool = false) {
        self.label = Text(verbatim: verbatimLabel)
        self.value = value
        self.monospaced = monospaced
    }

    var body: some View {
        if !value.isEmpty {
            HStack(alignment: .firstTextBaseline) {
                DetailLabel(text: label)
                Text(value)
                    .font(monospaced ? .callout.monospacedDigit() : .callout)
                    .textSelection(.enabled)
                Spacer()
            }
        }
    }
}

/// The right-aligned caption that names a row.
private struct DetailLabel: View {
    let text: Text

    var body: some View {
        text
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(width: 110, alignment: .trailing)
    }
}

/// Loading / auth-required / error state for sections that depend on the
/// async CAOM2 fetch.
struct AsyncStateBanner: View {
    let model: ObservationDetailModel

    var body: some View {
        switch model.load {
        case .idle, .working:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading observation detail…").font(.caption).foregroundStyle(.secondary)
            }
            .padding(8)
        case .failed(let problem, _):
            HStack(spacing: 8) {
                Label(problem.message, systemImage: problem.kind == .signInRequired ? "lock.shield" : ProblemView.symbol(problem.kind))
                    .font(.caption)
                    .foregroundStyle(problem.retry ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                if problem.retry {
                    Button("Try Again") { Task { await model.loadCAOM2() } }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
            }
            .padding(8)
        case .ready:
            EmptyView()
        }
    }
}

// MARK: - Overview tab

struct ObservationOverviewSection: View {
    let model: ObservationDetailModel

    var body: some View {
        VStack(spacing: 12) {
            targetCard
            instrumentCard
            proposalCard
            if model.caom2 == nil {
                AsyncStateBanner(model: model)
            }
        }
    }

    private var targetCard: some View {
        let t = model.caom2?.target
        let rowName = model.targetName
        return DetailCard(title: "Target", symbol: "scope") {
            DetailRow(label: "Name", value: t?.name ?? rowName)
            DetailRow(label: "Type", value: t?.type ?? "")
            if let redshift = t?.redshift {
                DetailRow(label: "Redshift", value: String(format: "%.4f", redshift), monospaced: true)
            }
            if let moving = t?.moving {
                DetailRow(label: "Moving", value: moving ? String(localized: "Yes") : String(localized: "No"))
            }
            if let standard = t?.standard, standard {
                DetailRow(label: "Standard", value: String(localized: "Yes"))
            }
            if let kw = t?.keywords, !kw.isEmpty {
                DetailRow(label: "Keywords", value: kw.joined(separator: ", "))
            }
        }
    }

    private var instrumentCard: some View {
        let scope = model.caom2?.telescope
        let inst = model.caom2?.instrument
        let rowInstrument = model.columns.value(in: model.result, forID: "instrument")
        return DetailCard(title: "Instrument", symbol: "antenna.radiowaves.left.and.right") {
            DetailRow(label: "Telescope", value: scope?.name ?? "")
            DetailRow(label: "Instrument", value: inst?.name ?? rowInstrument)
            if let kw = inst?.keywords, !kw.isEmpty {
                DetailRow(label: "Keywords", value: kw.joined(separator: ", "))
            }
        }
    }

    private var proposalCard: some View {
        let p = model.caom2?.proposal
        let rowPI = model.columns.value(in: model.result, forID: "piname")
        let rowPropID = model.columns.value(in: model.result, forID: "proposalid")
        return DetailCard(title: "Proposal", symbol: "doc.text") {
            DetailRow(label: "ID", value: p?.id ?? rowPropID)
            DetailRow(label: "PI", value: p?.pi ?? rowPI)
            DetailRow(label: "Project", value: p?.project ?? "")
            DetailRow(label: "Title", value: p?.title ?? "")
            if let kw = p?.keywords, !kw.isEmpty {
                DetailRow(label: "Keywords", value: kw.joined(separator: ", "))
            }
        }
    }
}

// MARK: - Coverage tab

struct ObservationCoverageSection: View {
    let model: ObservationDetailModel

    var body: some View {
        VStack(spacing: 12) {
            if let caom2 = model.caom2 {
                ForEach(Array(caom2.planes.enumerated()), id: \.offset) { _, plane in
                    planeCard(plane)
                }
                if caom2.planes.isEmpty {
                    Label("No plane coverage data.", systemImage: "info.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                AsyncStateBanner(model: model)
            }
        }
    }

    @ViewBuilder
    private func planeCard(_ plane: CAOM2Observation.Plane) -> some View {
        DetailCard(verbatimTitle: planeTitle(plane), symbol: "rectangle.stack") {
            if let pos = plane.position {
                positionRows(pos)
            }
            if let energy = plane.energy {
                energyRows(energy)
            }
            if let time = plane.time {
                timeRows(time)
            }
            if let pol = plane.polarization, !pol.states.isEmpty {
                DetailRow(label: "Polarization", value: pol.states.joined(separator: ", "))
            }
        }
    }

    private func planeTitle(_ plane: CAOM2Observation.Plane) -> String {
        var parts: [String] = [String(localized: "Plane: \(plane.productID)")]
        if let cl = plane.calibrationLevel {
            parts.append("L\(cl)")
        }
        if let dpt = plane.dataProductType { parts.append(dpt) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func positionRows(_ pos: CAOM2Observation.Position) -> some View {
        if let dim = pos.dimensionPixels {
            DetailRow(label: "Pixels", value: "\(dim.naxis1) × \(dim.naxis2)", monospaced: true)
        }
        if let r = pos.resolutionArcsec {
            DetailRow(label: "Resolution",
                      value: String(format: "%.3f\u{2033}", r),
                      monospaced: true)
        }
        if let s = pos.sampleSizeArcsec {
            DetailRow(label: "Pixel scale",
                      value: String(format: "%.3f\u{2033}/px", s),
                      monospaced: true)
        }
        if !pos.polygon.isEmpty {
            DetailRow(label: "Footprint", value: "\(pos.polygon.count)-vertex polygon")
        }
    }

    @ViewBuilder
    private func energyRows(_ e: CAOM2Observation.Energy) -> some View {
        if let lower = e.lowerMetres {
            DetailRow(label: "Min wavelength",
                      value: SpectralFormatter(unit: Self.pickEnergyUnit(lower)).format(String(lower)),
                      monospaced: true)
        }
        if let upper = e.upperMetres {
            DetailRow(label: "Max wavelength",
                      value: SpectralFormatter(unit: Self.pickEnergyUnit(upper)).format(String(upper)),
                      monospaced: true)
        }
        if let band = e.bandpassName, !band.isEmpty {
            DetailRow(label: "Filter", value: band)
        }
        if let emBand = e.emBand, !emBand.isEmpty {
            DetailRow(label: "EM band", value: emBand)
        }
        if let r = e.resolvingPower {
            DetailRow(label: "R", value: String(format: "%.0f", r), monospaced: true)
        }
    }

    /// Pick the most readable unit for a metre wavelength: nm for visible/UV,
    /// μm for IR, m for radio. Falls back to metres for extremes.
    static func pickEnergyUnit(_ metres: Double) -> SpectralUnit {
        guard metres.isFinite, metres > 0 else { return .metres }
        switch metres {
        case ..<1e-9:       return .angstroms
        case 1e-9..<1e-6:   return .nanometres
        case 1e-6..<1e-3:   return .micrometres
        case 1e-3..<1:      return .millimetres
        default:            return .metres
        }
    }

    @ViewBuilder
    private func timeRows(_ t: CAOM2Observation.Time) -> some View {
        if let lower = t.lowerMJD {
            DetailRow(label: "Start", value: MJDFormatter().format(String(lower)), monospaced: true)
        }
        if let upper = t.upperMJD {
            DetailRow(label: "End", value: MJDFormatter().format(String(upper)), monospaced: true)
        }
        if let exp = t.exposureSeconds {
            DetailRow(label: "Exposure",
                      value: FixedDurationFormatter(unit: .seconds).format(String(exp)),
                      monospaced: true)
        }
    }
}

// MARK: - Files tab

struct ObservationFilesSection: View {
    let model: ObservationDetailModel
    /// Where a file is downloaded and kept (plan 34 F); nil opens it on
    /// CADC instead.
    var research: ResearchModel? = nil
    /// The observation's links, for the record a file joins when Research
    /// does not keep the observation yet.
    var dataLink: DataLinkResult? = nil

    @Environment(\.openURL) private var openURL
    @State private var removing: KeptFile?
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 12) {
            if let caom2 = model.caom2 {
                if research != nil { DownloadFolderLine() }
                if let failure {
                    Label(failure, systemImage: "xmark.circle")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                ForEach(Array(caom2.planes.enumerated()), id: \.offset) { _, plane in
                    planeFiles(plane)
                }
                if caom2.planes.allSatisfy(\.artifacts.isEmpty) {
                    Label("No artifacts published for this observation.",
                          systemImage: "info.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                AsyncStateBanner(model: model)
            }
        }
        .uiPresented("Remove a File?", .confirmation, item: $removing)
        .confirmationDialog(String(localized: "Remove \(removing?.name ?? "")?"), isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { file in
            Button("Remove File", role: .destructive) { remove(file) }
        } message: { _ in
            Text("The file is deleted from this computer. The observation stays in Research, with its notes, and you can download the file again.")
        }
    }

    @ViewBuilder
    private func planeFiles(_ plane: CAOM2Observation.Plane) -> some View {
        if !plane.artifacts.isEmpty {
            DetailCard(title: LocalizedStringKey("Plane: \(plane.productID)"), symbol: "doc.zipper") {
                ForEach(Array(plane.artifacts.enumerated()), id: \.offset) { _, artifact in
                    artifactRow(artifact)
                }
            }
        }
    }

    @ViewBuilder
    private func artifactRow(_ artifact: CAOM2Observation.Artifact) -> some View {
        let filename = ResearchFiles.Source.artifact(uri: artifact.uri).name
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(filename)
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(Text(artifact.uri))
                Spacer()
                fileActions(artifact, filename)
            }
            HStack(spacing: 12) {
                if let pt = artifact.productType, !pt.isEmpty {
                    Text(pt)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.tertiary, in: Capsule())
                }
                if let length = artifact.contentLength {
                    Text(SharedFormatters.bytes(length))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if let type = artifact.contentType {
                    Text(type)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }

    /// Download; downloading; or kept — open, show, remove (plan 34 F).
    @ViewBuilder
    private func fileActions(_ artifact: CAOM2Observation.Artifact, _ filename: String) -> some View {
        if let research {
            switch research.files.state(of: filename, publisherID: model.publisherID) {
            case .notKept:
                Button {
                    failure = nil
                    let details = model.downloadedObservation(dataLink: dataLink)
                    Task {
                        do {
                            try await research.files.download(.artifact(uri: artifact.uri), for: details)
                        } catch {
                            failure = String(localized: "\(filename) was not downloaded: \(error.localizedDescription)")
                        }
                    }
                } label: {
                    Image(systemName: "arrow.down.circle")
                }
                .buttonStyle(.borderless)
                .help(Text("Download into \(DownloadsFolder.url.lastPathComponent)"))
                .accessibilityLabel("Download \(filename)")
            case .downloading:
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Downloading \(filename)")
            case .kept(let file):
                KeptFileButtons(file: file, research: research) { removing = file }
            }
        } else if let url = TAPClient.downloadURL(publisherID: artifact.uri) {
            Button {
                openURL(url)
            } label: {
                Image(systemName: "arrow.down.circle")
            }
            .buttonStyle(.borderless)
            .help(Text("Download"))
            .accessibilityLabel("Download \(filename)")
        }
    }

    private func remove(_ file: KeptFile) {
        removing = nil
        failure = nil
        guard let research,
              let record = research.observationStore.whole(publisherID: model.publisherID) else { return }
        Task {
            do {
                try await research.removeFile(named: file.name, of: record)
            } catch {
                failure = String(localized: "\(file.name) was not removed: \(error.localizedDescription)")
            }
        }
    }
}

/// A kept file's buttons: open, show in the Finder, and the trash that
/// removes it (plan 34 F).
struct KeptFileButtons: View {
    let file: KeptFile
    let research: ResearchModel
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            #if os(macOS)
            Button { research.open(file) } label: { Image(systemName: "arrow.up.forward.square") }
                .help(Text("Open"))
                .accessibilityLabel("Open \(file.name)")
            Button { research.reveal(file) } label: { Image(systemName: "folder") }
                .help(Text("Show in Finder"))
                .accessibilityLabel("Show \(file.name) in Finder")
            #endif
            Button(role: .destructive, action: onRemove) { Image(systemName: "trash") }
                .help(Text("Remove File…"))
                .accessibilityLabel("Remove \(file.name)")
        }
        .buttonStyle(.borderless)
    }
}

// MARK: - Provenance tab

struct ObservationProvenanceSection: View {
    let model: ObservationDetailModel
    @Environment(\.openURL) private var openURL

    /// The reference as a link, when it is a web address: it comes from the
    /// record, and may be a bibcode, a DOI or another kind of URL.
    static func webLink(_ reference: String) -> URL? {
        guard let url = URL(string: reference), ["http", "https"].contains(url.scheme?.lowercased()),
              url.host?.isEmpty == false else { return nil }
        return url
    }

    var body: some View {
        VStack(spacing: 12) {
            if let caom2 = model.caom2 {
                ForEach(Array(caom2.planes.enumerated()), id: \.offset) { _, plane in
                    planeProvenance(plane)
                }
                if caom2.planes.allSatisfy({ $0.provenance == nil && $0.metrics == nil && $0.quality == nil }) {
                    Label("No provenance data.", systemImage: "info.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                AsyncStateBanner(model: model)
            }
        }
    }

    @ViewBuilder
    private func planeProvenance(_ plane: CAOM2Observation.Plane) -> some View {
        if plane.provenance != nil || plane.metrics != nil || plane.quality != nil {
            DetailCard(title: LocalizedStringKey("Plane: \(plane.productID)"), symbol: "scroll") {
                if let p = plane.provenance {
                    DetailRow(label: "Pipeline", value: p.name ?? "")
                    DetailRow(label: "Version", value: p.version ?? "")
                    DetailRow(label: "Project", value: p.project ?? "")
                    DetailRow(label: "Producer", value: p.producer ?? "")
                    DetailRow(label: "Run ID", value: p.runID ?? "")
                    if let ref = p.reference, let url = Self.webLink(ref) {
                        HStack(alignment: .firstTextBaseline) {
                            DetailLabel(text: Text("Reference"))
                            Button(ref) { openURL(url) }
                                .platformLinkButton()
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                        }
                    } else {
                        DetailRow(label: "Reference", value: p.reference ?? "")
                    }
                    if !p.inputs.isEmpty {
                        DetailRow(label: "Inputs", value: "\(p.inputs.count)")
                    }
                }
                if let q = plane.quality, !q.isEmpty {
                    DetailRow(label: "Quality", value: q)
                }
                if let m = plane.metrics {
                    if let v = m.magLimit { DetailRow(label: "Mag limit", value: String(format: "%.2f", v), monospaced: true) }
                    if let v = m.background { DetailRow(label: "Background", value: String(format: "%.4g", v), monospaced: true) }
                    if let v = m.sourceNumberDensity { DetailRow(label: "Source density", value: String(format: "%.4g", v), monospaced: true) }
                }
            }
        }
    }
}

// MARK: - Raw tab

struct ObservationRawSection: View {
    let model: ObservationDetailModel

    var body: some View {
        DetailCard(title: "All Columns", symbol: "tablecells") {
            ForEach(model.columns.list) { col in
                let raw = model.columns.value(in: model.result, forID: col.id)
                if !raw.isEmpty && col.id != "download" && col.id != "preview" {
                    DetailRow(
                        verbatimLabel: col.label,
                        value: CellFormatterRegistry.format(id: col.id, raw: raw),
                        monospaced: true
                    )
                }
            }
        }
    }
}
