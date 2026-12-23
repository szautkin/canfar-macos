// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import SwiftUI
import VerbinalKit

/// Settings ▸ Endpoints — every CANFAR/CADC service base URL the app
/// talks to, with its effective value and where that value came from
/// (user override > registry resolution > CANFAR default), plus the
/// registry-refresh status and controls.
///
/// Edits use local buffers committed on Return, on leaving the field, or on
/// leaving the tab (never bound raw to the service), and apply at once:
/// services read the endpoints in use on each request (plan 53).
struct EndpointsSettingsTab: View {
    @Environment(AppState.self) private var appState

    /// Local edit buffers, keyed by field. Committed on submit; seeded
    /// from the stored overrides on appear.
    @State private var buffers: [EndpointField: String] = [:]
    @State private var invalidFields: Set<EndpointField> = []
    /// The field being typed in: leaving it keeps what was typed (plan 44,
    /// live: "I cannot update the storage, it does not pick it up, we do not
    /// have save button there" — only Return kept it, and nothing said so).
    @FocusState private var editing: EndpointField?
    @State private var resetConfirmShown = false

    /// Self-test state: true while probes are in flight, plus the last
    /// per-service reachability snapshot from the shared probe engine.
    @State private var isTesting = false
    @State private var connectionTest: Task<Void, Never>?
    @State private var testResults: [GetServiceHealthTool.Output.Service] = []

    private var settings: EndpointSettingsService { appState.endpointSettings }
    private var registry: EndpointRegistryService { appState.endpointRegistry }

    var body: some View {
        Form {
            registrySection
            endpointsSection(
                title: "Authentication",
                fields: [.loginBaseURL, .acBaseURL],
                footer: "The login service validates CADC credentials; the account service backs the science platform."
            )
            endpointsSection(
                title: "Science Platform",
                fields: [.skahaBaseURL, .storageBaseURL],
                footer: "Skaha launches sessions; the storage base is the VOSpace nodes root the file browser starts from."
            )
            endpointsSection(
                title: "Archive & Data",
                fields: [.archiveBaseURL, .externalBaseURL],
                footer: "The archive base hosts TAP (argus), CAOM2 metadata, DataLink, and direct downloads. External URLs open in the browser."
            )
            resetSection
            testConnectionsSection
            CatalogueMirrorsSection()
        }
        .formStyle(.grouped)
        .onAppear(perform: seedBuffers)
        .onChange(of: editing) { left, _ in
            if let left { commit(left) }
        }
        .onDisappear {
            for field in EndpointField.allCases where isUnsaved(field) { commit(field) }
            connectionTest?.cancel()
            isTesting = false
        }
    }

    // MARK: - Registry status + its own endpoint

    private var registrySection: some View {
        Section {
            endpointRow(for: .registryBaseURL)

            HStack(spacing: 10) {
                switch registry.refreshState {
                case .refreshing:
                    ProgressView()
                        .controlSize(.small)
                    Text("Contacting the registry…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .failed(let message):
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .idle:
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    if let cached = registry.cached {
                        Text("Resolved \(cached.perService.count) services \(cached.fetchedAt, format: .relative(presentation: .named)).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Not resolved yet — using configured values.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Refresh Now") {
                    // A click leaves the field focused: keep what is typed first, so
                    // the registry asked is the one on screen.
                    if isUnsaved(.registryBaseURL) { commit(.registryBaseURL) }
                    guard !invalidFields.contains(.registryBaseURL) else { return }
                    Task { await registry.refresh() }
                }
                .controlSize(.small)
                .disabled(registry.refreshState == .refreshing)
            }

            if let warnings = registry.cached?.warnings, !warnings.isEmpty {
                ForEach(warnings, id: \.self) { warning in
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("IVOA Registry")
        } footer: {
            Text(Self.registryFooter)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Endpoint groups

    private func endpointsSection(title: LocalizedStringKey, fields: [EndpointField], footer: LocalizedStringKey) -> some View {
        Section {
            ForEach(fields) { field in
                endpointRow(for: field)
            }
        } header: {
            Text(title)
        } footer: {
            Text(footer)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func endpointRow(for field: EndpointField) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                TextField(
                    field.title,
                    text: bufferBinding(for: field),
                    prompt: Text(field.defaultValue)
                )
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .focused($editing, equals: field)
                .onSubmit { commit(field) }

                if settings.overrides[field] != nil {
                    Button {
                        settings.clearOverride(for: field)
                        buffers[field] = ""
                        invalidFields.remove(field)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Remove the override and fall back to the resolved/default value")
                    .accessibilityLabel("Clear override")
                }
            }

            HStack(spacing: 6) {
                sourceBadge(for: field)
                Text(registry.effectiveValue(for: field))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }

            if invalidFields.contains(field) {
                Text("Enter a full http(s) URL, e.g. \(field.defaultValue)")
                    .font(.caption2)
                    .foregroundStyle(.red)
            } else if isUnsaved(field) {
                Text("Not saved yet: press Return, or leave the field.")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 2)
    }

    private func sourceBadge(for field: EndpointField) -> some View {
        let (label, tint): (LocalizedStringKey, Color) = switch registry.source(for: field) {
        case .override: ("Override", .orange)
        case .resolved: ("Resolved", .blue)
        case .defaultValue: ("Default", .secondary)
        }
        return badgePill(label, tint: tint)
    }

    private func badgePill(_ label: LocalizedStringKey, tint: Color) -> some View {
        Text(label)
            .font(.caption2.bold())
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(tint.opacity(0.15), in: Capsule())
            .foregroundStyle(tint)
    }

    // MARK: - Reset

    private var resetSection: some View {
        Section {
            Button("Reset All to Defaults", role: .destructive) {
                resetConfirmShown = true
            }
            .uiPresented("Reset Endpoints?", .confirmation, isPresented: $resetConfirmShown)
            .confirmationDialog(
                "Remove all endpoint overrides?",
                isPresented: $resetConfirmShown
            ) {
                Button("Reset All", role: .destructive) {
                    settings.resetToDefaults()
                    buffers = [:]
                    invalidFields = []
                }
            } message: {
                Text("Registry-resolved values and CANFAR defaults apply at once.")
            }
        }
    }

    // MARK: - Test connections

    /// Self-test: probe every configured deployment endpoint for
    /// reachability + latency, reusing the same engine that backs the
    /// `get_service_health` MCP tool. Scope is the configured deployment
    /// services only — the global VizieR mirrors are excluded (matching the
    /// Windows client's self-test scope).
    private var testConnectionsSection: some View {
        Section {
            HStack(spacing: 10) {
                if isTesting {
                    ProgressView()
                        .controlSize(.small)
                    Text("Probing endpoints…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if testResults.isEmpty {
                    Text("Not tested yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Probed \(testResults.count) services.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Test Connections") {
                    runConnectionTests()
                }
                .controlSize(.small)
                .disabled(isTesting)
            }

            ForEach(testResults, id: \.name) { result in
                testResultRow(result)
            }
        } header: {
            Text("Test Connections")
        } footer: {
            Text("Probes each service's /availability endpoint for reachability, at the addresses in use now, not unsaved edits. The catalogue mirrors are checked below.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func testResultRow(_ result: GetServiceHealthTool.Output.Service) -> some View {
        HStack(spacing: 8) {
            statusPill(for: result.status)
            VStack(alignment: .leading, spacing: 1) {
                Text(result.name)
                    .font(.caption)
                Text(result.host)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer()
            if let latency = result.latencyMs {
                Text("\(latency) ms")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 1)
    }

    /// Colored status pill — same capsule treatment as `sourceBadge`.
    /// `status` is the engine's raw string: `ok` / `degraded` / `down`.
    private func statusPill(for status: String) -> some View {
        let (label, tint): (LocalizedStringKey, Color) = switch status {
        case "ok": ("OK", .green)
        case "degraded": ("Degraded", .orange)
        case "skipped": ("Skipped", .secondary)
        default: ("Down", .red)
        }
        return badgePill(label, tint: tint)
    }

    private func runConnectionTests() {
        guard !isTesting else { return }
        isTesting = true
        testResults = []
        // Scope to the configured deployment services only: the catalogue
        // mirrors have their own section and check (plan 58). Probe the
        // effective values: the ones the services use now.
        let endpoints = GetServiceHealthTool.deploymentEndpoints(for: registry.effectiveEndpoints(), mirrors: [])
        connectionTest = Task {
            let output = await GetServiceHealthTool.runCanonicalProbes(endpoints: endpoints)
            // Stopped with the tab: what was cut short says nothing of the services.
            guard !Task.isCancelled else { return }
            testResults = output.services
            isTesting = false
        }
    }

    // MARK: - Buffer plumbing

    private func seedBuffers() {
        for field in EndpointField.allCases where buffers[field] == nil {
            buffers[field] = settings.overrides[field] ?? ""
        }
    }

    private func bufferBinding(for field: EndpointField) -> Binding<String> {
        Binding(
            get: { buffers[field] ?? "" },
            set: { buffers[field] = $0 }
        )
    }

    /// What is typed in `field` and not kept yet.
    private func isUnsaved(_ field: EndpointField) -> Bool {
        Self.isUnsaved(buffers[field] ?? "", saved: settings.overrides[field])
    }

    /// Typed, and not what is kept: blank is no override.
    /// How often the registry is asked again, from the one constant: it
    /// said "daily" while it was every 6 hours (QA 83, 83-H-2).
    static var registryFooter: String {
        let hours = Int(EndpointRegistryService.freshFor / 3600)
        return String(localized: "Service locations are pulled from the registry's resource-caps document, cached locally, and re-checked every \(hours) hours. Overrides always win over resolved values.")
    }

    static func isUnsaved(_ typed: String, saved: String?) -> Bool {
        EndpointOverrides.normalize(typed) != saved
    }

    private func commit(_ field: EndpointField) {
        let raw = buffers[field] ?? ""
        guard let normalized = EndpointOverrides.normalize(raw) else {
            // Blank = clear the override.
            settings.clearOverride(for: field)
            invalidFields.remove(field)
            return
        }
        guard EndpointOverrides.isValidBase(normalized) else {
            invalidFields.insert(field)
            return
        }
        invalidFields.remove(field)
        settings.setOverride(normalized, for: field)
    }
}
#endif
