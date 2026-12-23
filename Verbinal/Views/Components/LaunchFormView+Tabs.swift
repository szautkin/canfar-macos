// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

// The Mac's alone, as LaunchFormView is (project.yml leaves it out of iOS).
#if os(macOS)
/// The launch form's Standard and Advanced tabs.
extension LaunchFormView {

    // MARK: - Standard Form

    @ViewBuilder
    var standardForm: some View {
        Form {
            sessionTypeRow

            registryRow

            LabeledContent("Project") {
                HStack(spacing: 4) {
                    SearchablePicker(title: "Project", selection: $model.selectedProject,
                                     options: model.projects, label: { $0 })
                    DefaultStarButton(isOn: model.isSelectedProjectDefault,
                                      tipOn: "Current default — tap to clear",
                                      tipOff: "Set as default project") {
                        model.toggleDefaultProject()
                    }
                    .disabled(model.selectedProject.isEmpty)
                }
            }

            LabeledContent("Container Image") {
                HStack(spacing: 4) {
                    SearchablePicker(title: "Container Image", selection: $model.selectedImage,
                                     options: model.images.map(Optional.some), label: { $0?.label ?? "" },
                                     placeholder: "Select an image")
                    DefaultStarButton(isOn: model.isSelectedImageDefault,
                                      tipOn: "Current default — tap to clear",
                                      tipOff: "Set as default container image") {
                        model.toggleDefaultImage()
                    }
                    .disabled(model.selectedImage == nil)
                    if let discoveryModel = imageDiscoveryModel {
                        Button {
                            showImageDiscovery = true
                        } label: {
                            // ZStack badge pattern mirrors
                            // ContentViewToolbars.agentProposalsToolbarItem —
                            // small numeric pill in the top-right
                            // corner when a count is present.
                            // 2026-05-19 addition: surfaces the
                            // in-flight probe count even when the
                            // discovery sheet is closed, so the
                            // user retains awareness of work
                            // continuing in the background.
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: "magnifyingglass.circle")
                                    .font(.callout)
                                let runningCount = discoveryModel.inFlightProbeCount
                                if runningCount > 0 {
                                    Text("\(runningCount)")
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(Color.accentColor, in: Capsule())
                                        .foregroundStyle(.white)
                                        .offset(x: 8, y: -6)
                                }
                            }
                        }
                        .buttonStyle(.borderless)
                        .help(magnifierHelp(probesRunning: discoveryModel.inFlightProbeCount))
                        .accessibilityLabel(magnifierAccessibilityLabel(probesRunning: discoveryModel.inFlightProbeCount))
                        .opens("Image Content Discovery")
                    }
                }
            }

            sessionNameRow

            ResourceFormSection(
                resourceType: $model.resourceType,
                cores: $model.cores,
                ram: $model.ram,
                coreOptions: model.coreOptions,
                ramOptions: model.ramOptions,
                gpus: .oneOrNone($model.usesAGPU, offered: model.gpuOffer.offersAny),
                isDefault: model.isSelectedResourcesDefault,
                onToggleDefault: { model.toggleDefaultResources() }
            )
        }
        .launchFormStyle()

        // Centred here so that a hint rings the button, not the whole row.
        centred(launchButton("Launch Session", from: .standard, ready: model.selectedImage != nil)
            .pointable("portal.launch"))

        cacheStatusBar
    }

    /// Small footer showing cache freshness + manual refresh.
    @ViewBuilder
    private var cacheStatusBar: some View {
        if let age = model.cacheAgeDescription {
            HStack(spacing: 6) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Text("Images cached \(age)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Button("Refresh") {
                    Task { await model.refreshImages() }
                }
                .buttonStyle(.borderless)
                .controlSize(.mini)
                .font(.caption2)
                .disabled(model.options.isWorking)
                Spacer()
            }
            .padding(.top, 2)
        }
    }

    // MARK: - Advanced Form

    @ViewBuilder
    var advancedForm: some View {
        Form {
            sessionTypeRow

            if !model.repositories.isEmpty {
                registryRow
            }

            TextField("Container Image URL", text: $model.customImageUrl)
                .textFieldStyle(.roundedBorder)

            Section("Registry Authentication (optional)") {
                TextField("Username", text: $model.repositoryUsername)
                SecureField("Secret", text: $model.repositorySecret)
            }

            sessionNameRow

            ResourceFormSection(
                resourceType: $model.resourceType,
                cores: $model.cores,
                ram: $model.ram,
                coreOptions: model.coreOptions,
                ramOptions: model.ramOptions,
                gpus: .upTo($model.gpus, model.gpuOffer),
                isDefault: model.isSelectedResourcesDefault,
                onToggleDefault: { model.toggleDefaultResources() }
            )
        }
        .launchFormStyle()

        centred(launchButton("Launch (Custom Image)", from: .advanced,
                             ready: !model.customImageUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
    }

    // MARK: - What the two forms share

    private var sessionTypeRow: some View {
        LabeledContent("Session Type") {
            HStack(spacing: 4) {
                Picker("", selection: $model.selectedType) {
                    ForEach(model.sessionTypes, id: \.self) { type in
                        Text(verbatim: SessionDisplay.typeName(type)).tag(type)
                    }
                }
                .labelsHidden()
                DefaultStarButton(isOn: model.isSelectedSessionTypeDefault,
                                  tipOn: "Current default — tap to clear",
                                  tipOff: "Set as default session type") {
                    model.toggleDefaultSessionType()
                }
            }
        }
    }

    private var registryRow: some View {
        Picker("Registry", selection: $model.repositoryHost) {
            ForEach(model.repositories, id: \.self) { repo in
                Text(repo).tag(repo)
            }
        }
        .disabled(model.repositories.count <= 1)
    }

    private var sessionNameRow: some View {
        HStack {
            TextField("Session Name", text: $model.sessionName)
            Button {
                model.generateSessionName()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Generate a new session name")
            .help("Suggest a fresh name")
        }
    }

    private func centred(_ content: some View) -> some View {
        HStack {
            Spacer()
            content
            Spacer()
        }
    }

    private func launchButton(_ title: LocalizedStringKey, from tab: SessionLaunchModel.FormTab, ready: Bool) -> some View {
        Button {
            launch(from: tab)
        } label: {
            HStack {
                Image(systemName: "play.fill")
                Text(title)
            }
            .padding(.horizontal, 24)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(model.isLaunching || model.isAtSessionLimit || !ready)
    }

    private func launch(from tab: SessionLaunchModel.FormTab) {
        model.clearLaunchOutcome()
        showLaunchProgress = true
        Task {
            await model.launch(from: tab)
            // The progress window put away while it ran: nothing else would save the launch.
            if !showLaunchProgress, model.launchSuccess { model.savePendingRecentLaunch() }
        }
    }

    // MARK: - The image search

    /// Tooltip for the magnifier icon; with probes running, their number too.
    private func magnifierHelp(probesRunning: Int) -> String {
        switch probesRunning {
        case 0: String(localized: "Discover images by installed packages")
        case 1: String(localized: "Discover images by installed packages (1 probe running in background)")
        default: String(localized: "Discover images by installed packages (\(probesRunning) probes running in background)")
        }
    }

    /// The same, phrased to be read aloud.
    private func magnifierAccessibilityLabel(probesRunning: Int) -> String {
        switch probesRunning {
        case 0: String(localized: "Discover images by installed packages")
        case 1: String(localized: "Discover images by installed packages. 1 probe running in background.")
        default: String(localized: "Discover images by installed packages. \(probesRunning) probes running in background.")
        }
    }
}
#endif

extension View {
    /// How a launch form's rows are laid out: grouped, as tall as they are.
    func launchFormStyle() -> some View {
        formStyle(.grouped)
            #if os(macOS)
            .fixedSize(horizontal: false, vertical: true)
            #else
            .scrollDisabled(true)
            #endif
    }
}
