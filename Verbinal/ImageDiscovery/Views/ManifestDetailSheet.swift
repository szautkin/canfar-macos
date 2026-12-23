// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// Structured view of a discovered image's probe manifest.
///
/// 2026-05-21 Phase 3 of the UX-audit follow-up: the picky-
/// astronomer user wants to verify primary probe data without
/// digging through `~/Library/Application Support/.../*.json`.
/// This sheet renders every section of the manifest in a
/// disclosure-group layout (collapsed by default for the heavy
/// package lists; expandable on click) with copy-as-JSON and
/// reveal-in-Finder affordances in the footer.
///
/// Mirrors `FailureDetailSheet` styling — same header layout,
/// same dismiss flow, same selectable-text discipline — so the
/// two sheets feel like siblings of the same family.
struct ManifestDetailSheet: View {

    let manifest: ImageManifest
    @Environment(\.dismiss) private var dismiss
    @State private var didCopyJSON: Bool = false
    /// Puts the copy button's label back; a second click starts it over.
    @State private var copyReset: Task<Void, Never>?
    /// The cached manifest file, when there is one to reveal.
    @State private var localCopy: URL?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    identitySection
                    osSection
                    capabilitiesSection
                    if !manifest.pythonPackages.isEmpty { pythonSection }
                    if !manifest.condaEnvs.isEmpty { condaSection }
                    packageSection("r", title: "R packages")
                    packageSection("dpkg", title: "dpkg packages")
                    packageSection("rpm", title: "rpm packages")
                    packageSection("apk", title: "apk packages")
                    if let notes = manifest.probeNotes, !notes.isEmpty {
                        probeNotesSection(notes)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            footer
        }
        #if os(macOS)
        .frame(minWidth: 640, idealWidth: 760, minHeight: 440, idealHeight: 600)
        #endif
        .task(id: manifest.imageID) {
            let file = JSONManifestStore.existingFile(for: manifest.imageID, in: JSONManifestStore.defaultDirectory())
            localCopy = FileManager.default.fileExists(atPath: file.path) ? file : nil
        }
        .onDisappear { copyReset?.cancel() }
    }

    // MARK: - Header

    @ViewBuilder
    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "shippingbox")
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text("Image Content Manifest")
                    .font(.headline)
                Text(manifest.imageID)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                HStack(spacing: 8) {
                    Text("Probed \(SharedFormatters.userMediumDateTime.string(from: manifest.capturedAt))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Text("•").font(.caption2).foregroundStyle(.tertiary)
                    Text("schema v\(manifest.schemaVersion)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Text("•").font(.caption2).foregroundStyle(.tertiary)
                    Text("\(manifest.totalPackageCount) packages")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Sections

    private var identitySection: some View {
        section(title: "Identity", count: nil) {
            row(label: "Image ID", value: manifest.imageID)
            row(label: "Content hash", value: manifest.contentHash)
            row(label: "Probed at", value: SharedFormatters.userMediumDateTime.string(from: manifest.capturedAt))
        }
    }

    private var osSection: some View {
        section(title: "Operating System", count: nil) {
            row(label: "Family", value: manifest.osFamily)
            row(label: "Version", value: manifest.osVersion)
            if manifest.osRelease != "unknown" {
                row(label: "Release", value: manifest.osRelease)
            }
            row(label: "Kernel", value: manifest.kernel)
            if manifest.pythonVersion != "unknown" {
                row(label: "Python", value: manifest.pythonVersion)
            }
            if !manifest.shells.isEmpty {
                row(label: "Shells", value: manifest.shells.joined(separator: ", "))
            }
        }
    }

    private var capabilitiesSection: some View {
        section(title: "Capabilities", count: manifest.capabilities.count) {
            if manifest.capabilities.isEmpty {
                Text("None detected")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            } else {
                capabilityPills
            }
        }
    }

    private var capabilityPills: some View {
        FlowLayout(spacing: 6) {
            ForEach(manifest.capabilities, id: \.self) { tag in
                Text(tag)
                    .font(.caption2.bold())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.green.opacity(0.18), in: Capsule())
                    .foregroundStyle(Color.green)
            }
        }
    }

    @ViewBuilder
    private var pythonSection: some View {
        // The system's first, then each environment's, sorted by name.
        let sections = manifest.sections.filter { $0.ecosystem.hasPrefix("python") }
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(sections, id: \.ecosystem) { section in
                    if sections.count > 1 {
                        Text(section.ecosystem == "python" ? ImageManifest.PythonPackage.systemEnvironment
                             : String(section.ecosystem.dropFirst("python · ".count)))
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                    }
                    packageGrid(section.packages)
                }
            }
            .padding(.top, 4)
        } label: {
            sectionHeader(title: "Python packages", count: manifest.pythonPackages.count)
        }
    }

    @ViewBuilder
    private var condaSection: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                // By position: two envs may share a name.
                ForEach(Array(manifest.condaEnvs.enumerated()), id: \.offset) { _, env in
                    Text("\(env.name)  \(env.prefix)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    packageGrid(env.packages.map { ImageManifest.Package(name: $0.name, version: $0.version) })
                }
            }
            .padding(.top, 4)
        } label: {
            sectionHeader(title: "Conda envs", count: manifest.condaEnvs.count)
        }
    }

    @ViewBuilder
    private func packageSection(_ ecosystem: String, title: String) -> some View {
        if let section = manifest.sections.first(where: { $0.ecosystem == ecosystem }) {
            DisclosureGroup {
                packageGrid(section.packages)
                    .padding(.top, 4)
            } label: {
                sectionHeader(title: title, count: section.packages.count)
            }
        }
    }

    @ViewBuilder
    private func probeNotesSection(_ notes: String) -> some View {
        section(title: "Probe notes", count: nil) {
            Text(notes)
                .font(.caption2.monospaced())
                .foregroundStyle(.orange)
                .textSelection(.enabled)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
        }
    }

    // MARK: - Section primitives

    @ViewBuilder
    private func section<Content: View>(
        title: String,
        count: Int?,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            sectionHeader(title: title, count: count)
            content()
                .padding(.leading, 0)
        }
    }

    @ViewBuilder
    private func sectionHeader(title: String, count: Int?) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.callout.bold())
            if let count {
                Text("\(count)")
                    .font(.caption2.bold())
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.accentColor.opacity(0.18), in: Capsule())
                    .foregroundStyle(Color.accentColor)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private func row(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 100, alignment: .leading)
            Text(value)
                .font(.caption.monospaced())
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .lineLimit(2)
                .truncationMode(.middle)
        }
    }

    @ViewBuilder
    private func packageGrid(_ packages: [ImageManifest.Package]) -> some View {
        // Lazy: a system list runs to thousands. By position: a name may
        // be installed more than once.
        LazyVStack(alignment: .leading, spacing: 2) {
            ForEach(Array(packages.enumerated()), id: \.offset) { _, pkg in
                HStack {
                    Text(pkg.name)
                        .font(.caption.monospaced())
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(pkg.version)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
                .textSelection(.enabled)
            }
        }
    }

    // MARK: - Footer

    @ViewBuilder
    private var footer: some View {
        HStack(spacing: 12) {
            #if os(macOS)
            Button {
                revealLocalCopyInFinder()
            } label: {
                Label("Reveal in Finder", systemImage: "folder")
            }
            .disabled(localCopy == nil)
            .help("Open Finder with the cached manifest file highlighted.")
            #endif

            Button {
                copyManifestAsJSON()
            } label: {
                Label(
                    didCopyJSON ? "Copied" : "Copy as JSON",
                    systemImage: didCopyJSON ? "checkmark.circle.fill" : "doc.on.doc"
                )
            }
            .help("Copy the entire manifest as JSON to the clipboard.")
            .keyboardShortcut("c", modifiers: [.command, .shift])

            Spacer()

            Button("Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.bordered)
                .help("Close this dialog (⎋)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Actions

    #if os(macOS)
    /// Open Finder with the cached manifest file highlighted.
    private func revealLocalCopyInFinder() {
        if let localCopy { NSWorkspace.shared.activateFileViewerSelecting([localCopy]) }
    }
    #endif

    /// The manifest as the clipboard gets it.
    static func clipboardJSON(_ manifest: ImageManifest) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(manifest)).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// Encode the manifest as pretty-printed JSON and put it on
    /// the clipboard. Visual ack via the button label flip for
    /// ~1.5s. Encoding mirrors the on-disk format so a paste +
    /// `jq` round-trip matches what the cache file holds.
    private func copyManifestAsJSON() {
        guard let s = Self.clipboardJSON(manifest) else { return }
        PlatformClipboard.copy(s)
        didCopyJSON = true
        copyReset?.cancel()
        copyReset = Task {
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            didCopyJSON = false
        }
    }
}
