// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// The "Headless" tab of the launch form. Reads the image catalogue
/// from the parent's `SessionLaunchModel` (single source) and writes
/// launch state to `HeadlessLaunchModel`.
///
/// Why a tab and not a separate dashboard panel: it sits next to the
/// Standard / Advanced launch tabs because conceptually it's the same
/// affordance — "launch a thing on Skaha." The Background Jobs panel
/// (`HeadlessJobsView`) is the read surface for already-running jobs;
/// this is the write surface for new ones.
struct HeadlessLaunchTabView: View {
    @Bindable var model: HeadlessLaunchModel
    /// Image catalogue scoped to `type=headless`, keyed by project.
    var imagesByProject: [String: [ParsedImage]]
    var coreOptions: [Int]
    var ramOptions: [Int]
    /// What the platform offers in GPUs: a batch job takes 0, or one of them.
    var gpuOffer: GPUOffer
    var onLaunch: () -> Void

    private var availableProjects: [String] {
        Array(imagesByProject.keys).sorted()
    }

    var body: some View {
        let projects = availableProjects
        Form {
            LabeledContent("Job Name") {
                TextField("e.g. nightly-reduction", text: $model.sessionName)
                    .textFieldStyle(.roundedBorder)
            }

            if projects.isEmpty {
                Label(
                    "No headless images available for this account. Contact CADC support if you expect to see batch images here.",
                    systemImage: "exclamationmark.triangle"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                LabeledContent("Project") {
                    SearchablePicker(title: "Project", selection: $model.selectedProject,
                                     options: projects, label: { $0 })
                    // An image picked from elsewhere brings its project: it stays.
                    .onChange(of: model.selectedProject) { _, _ in model.followProject(in: imagesByProject) }
                }

                LabeledContent("Image") {
                    SearchablePicker(title: "Image", selection: $model.selectedImage,
                                     options: (imagesByProject[model.selectedProject] ?? []).map(Optional.some),
                                     label: { $0?.label ?? "" }, placeholder: "Select an image")
                }
            }

            LabeledContent("Command") {
                TextField("e.g. python /arc/home/me/reduce.py", text: $model.cmd)
                    .textFieldStyle(.roundedBorder)
                    .help("The command the container runs. Required.")
            }

            LabeledContent("Arguments") {
                TextField("optional, space-separated", text: $model.args)
                    .textFieldStyle(.roundedBorder)
                    .help("Single string of additional arguments. Skaha treats this as one parameter and splits it server-side.")
            }

            LabeledContent("Replicas") {
                Stepper(value: $model.replicas, in: 1...20) {
                    Text("\(model.replicas)")
                        .monospacedDigit()
                }
                .accessibilityLabel(Text("Replicas"))
                .accessibilityValue(Text("\(model.replicas)"))
                .help("Number of parallel container replicas. REPLICA_ID and REPLICA_COUNT are auto-injected as env vars.")
            }

            ResourceFormSection(
                resourceType: $model.resourceType,
                cores: $model.cores,
                ram: $model.ram,
                coreOptions: coreOptions,
                ramOptions: ramOptions,
                gpus: .upTo($model.gpus, gpuOffer)
            )

        }
        .formStyle(.grouped)
        .onAppear {
            model.gpuOffer = gpuOffer
            model.chooseFirst(in: imagesByProject)
        }
        .onChange(of: gpuOffer) { _, offer in model.gpuOffer = offer }
        .onChange(of: imagesByProject) { _, images in model.follow(images) }
        .launchFormStyle()

        // Same primary-action treatment as the Standard/Advanced tabs
        // (centered, prominent, large) — the three tabs of one launch
        // form must not present their CTA three different ways.
        HStack {
            Spacer()
            Button {
                onLaunch()
            } label: {
                HStack {
                    if model.isLaunching {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "play.fill")
                    }
                    Text(model.replicas > 1 ? "Launch \(model.replicas) Replicas" : "Launch Job")
                }
                .padding(.horizontal, 24)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!model.canLaunch || model.isLaunching)
            Spacer()
        }
    }
}
