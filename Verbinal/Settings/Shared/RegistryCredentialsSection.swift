// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import SwiftUI

/// Shared registry-host + credentials UI for the Image Discovery and
/// AI Compute Settings tabs.
///
/// Both tabs authenticate a Harbor/OCI host with the same one-way
/// secret model (SecureField + explicit Save/Remove, never read back)
/// and the same Docker Registry V2 token-auth "Test Connection" flow.
/// Each tab gives its own feature's `store`, which keeps its secret in a
/// Keychain service of its own.
struct RegistryCredentialsSection: View {
    @Bindable var form: RegistryCredentialsForm
    let store: RegistryCredentialsStore

    /// Optional footer appended after the shared credentials footer —
    /// AI Compute uses it to note its credentials are stored separately
    /// from Image Discovery.
    var credentialsFooterNote: String? = nil

    var body: some View {
        registrySection
            // Changed elsewhere: a field follows unless it is being edited.
            .onChange(of: store.registryHost) { old, new in if form.host == old { form.host = new } }
            .onChange(of: store.username) { old, new in if form.username == old { form.username = new } }
        credentialsSection
    }

    // MARK: - Sections

    private var registrySection: some View {
        Section {
            HStack {
                TextField("Registry host", text: $form.host, prompt: Text("images.canfar.net"))
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .onSubmit { form.saveHost(in: store) }
                Button("Save") { form.saveHost(in: store) }
                    .controlSize(.small)
                    .disabled(form.host == store.registryHost)
            }
        } header: {
            Text("Registry")
        } footer: {
            Text("Container registry the credentials below authenticate against. Default is the CANFAR Harbor host. Other registries (Docker Hub, Quay, GHCR) work too — set the host to match the image's prefix.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var credentialsSection: some View {
        Section {
            HStack {
                TextField("Username", text: $form.username, prompt: Text("CADC username"))
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .onSubmit { form.saveUsername(in: store) }
                Button("Save") { form.saveUsername(in: store) }
                    .controlSize(.small)
                    .disabled(form.username == store.username)
            }

            SecureField("Secret", text: $form.secret, prompt: Text(store.hasSecret ? "•••••••• (set)" : "Harbor CLI secret"))
                .textFieldStyle(.roundedBorder)
                .onSubmit { form.saveSecret(in: store) }

            HStack {
                Spacer()
                if store.hasSecret {
                    Button("Remove Secret", role: .destructive) { form.removeSecret(from: store) }
                        .controlSize(.small)
                }
                Button("Save Secret") { form.saveSecret(in: store) }
                    .controlSize(.small)
                    .disabled(!form.canSaveSecret)
                Button { form.test(store) } label: {
                    if form.isTesting {
                        HStack(spacing: 4) {
                            ProgressView().controlSize(.mini).scaleEffect(0.7)
                            Text("Testing…")
                        }
                    } else {
                        Text("Test Connection")
                    }
                }
                .controlSize(.small)
                .disabled(!form.canTest(store))
                .help("Verify the stored credentials by performing the Docker Registry V2 token-auth flow against the configured host.")
            }

            if let problem = form.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if form.savedSecret {
                Label("Secret saved to Keychain.", systemImage: "checkmark.seal")
                    .font(.caption)
                    .foregroundStyle(.green)
            }

            if let outcome = form.outcome {
                outcomeLabel(outcome)
            }
        } header: {
            Text("Credentials")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Stored in the macOS Keychain. Used to build the `x-skaha-registry-auth` header so Skaha can pull from private namespaces. The secret itself is never read back into this dialog — set or clear, not view. Click **Test Connection** to verify the credentials reach the registry first.")
                if let credentialsFooterNote {
                    Text(credentialsFooterNote)
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    /// Render a result row matching the case. Icon + colour communicate
    /// at a glance; the message text gives the reason.
    /// `textSelection(.enabled)` so the user can paste the error into a
    /// bug report. `.accessibilityLabel` surfaces the outcome to
    /// VoiceOver, not just the colour.
    @ViewBuilder
    private func outcomeLabel(_ outcome: OCIRegistryAuthProbe.Outcome) -> some View {
        switch outcome {
        case .success(let message):
            Label {
                Text(message).textSelection(.enabled)
            } icon: {
                Image(systemName: "checkmark.seal.fill")
                    .accessibilityLabel("Connection succeeded")
            }
            .font(.caption)
            .foregroundStyle(.green)

        case .unauthorized:
            Label {
                Text("Harbor rejected these credentials. Common cause: you entered your CADC password instead of the Harbor CLI secret (copy it from your Harbor user profile).")
                    .textSelection(.enabled)
            } icon: {
                Image(systemName: "xmark.octagon.fill")
                    .accessibilityLabel("Connection rejected")
            }
            .font(.caption)
            .foregroundStyle(.red)

        case .missingConfiguration(let reason):
            Label {
                Text(reason).textSelection(.enabled)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .accessibilityLabel("Configuration incomplete")
            }
            .font(.caption)
            .foregroundStyle(.orange)

        case .invalidChallenge(let message):
            Label {
                Text("Registry didn't return a recognisable auth challenge: \(message)")
                    .textSelection(.enabled)
            } icon: {
                Image(systemName: "questionmark.diamond.fill")
                    .accessibilityLabel("Unexpected registry response")
            }
            .font(.caption)
            .foregroundStyle(.orange)

        case .networkError(let message):
            Label {
                Text("Couldn't reach the registry: \(message)")
                    .textSelection(.enabled)
            } icon: {
                Image(systemName: "wifi.exclamationmark")
                    .accessibilityLabel("Network error")
            }
            .font(.caption)
            .foregroundStyle(.red)
        }
    }
}
#endif
