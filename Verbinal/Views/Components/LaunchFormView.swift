// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct LaunchFormView: View {
    @Bindable var model: SessionLaunchModel
    /// Optional headless model — when provided, a third "Headless"
    /// tab appears. `nil` keeps the form to its prior shape, used by
    /// surfaces that don't load a HeadlessService (e.g. tests / iOS).
    var headlessModel: HeadlessLaunchModel?
    /// Optional image-discovery model — when provided, a magnifier
    /// icon next to the image picker opens a sheet that lets the
    /// user search images by installed packages. `nil` hides the
    /// affordance.
    var imageDiscoveryModel: ImageDiscoveryModel?
    var onLaunched: (() -> Void)?
    @Environment(AppState.self) private var appState
    @State private var showLaunchProgress = false
    @State private var showImageDiscovery = false

    /// Bridge AppState's `launchFormTab` enum to the integer the
    /// segmented Picker expects. Keeping the picker's tag scheme
    /// (0/1/2) avoids touching the rest of the view; the binding
    /// just adapts the storage.
    private var selectedTabBinding: Binding<Int> {
        Binding(
            get: { appState.launchFormTab.rawValue },
            set: { appState.launchFormTab = AppState.LaunchFormTab(rawValue: $0) ?? .standard }
        )
    }
    private var selectedTab: Int { appState.launchFormTab.rawValue }

    /// The tabs shown, in order: Headless only with its model.
    private var tabs: [AppState.LaunchFormTab] {
        headlessModel != nil ? [.standard, .advanced, .headless] : [.standard, .advanced]
    }

    /// ⌃⇥ and ⌃⇧⇥, the next tab and the one before, round, as in a tab view:
    /// from any field, and whether or not Keyboard navigation is on in System
    /// Settings ▸ Keyboard. Without it, Tab reaches only the text fields, never
    /// the tabs. The keys' buttons are unseen, and out of the Tab order and of
    /// VoiceOver: the segmented control is the tabs' one control.
    private var tabKeys: some View {
        ZStack {
            Button { stepTab(by: 1) } label: { Text(verbatim: "Next tab") }
                .keyboardShortcut(.tab, modifiers: .control)
                .focusable(false)
            Button { stepTab(by: -1) } label: { Text(verbatim: "Previous tab") }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
                .focusable(false)
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func stepTab(by step: Int) {
        let tabs = tabs
        let at = tabs.firstIndex(of: appState.launchFormTab) ?? 0
        appState.launchFormTab = tabs[(at + step + tabs.count) % tabs.count]
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Label("Launch Session", systemImage: "play.circle")
                    .font(.headline)

                if model.isAtSessionLimit, appState.launchFormTab.isBoundBySessionLimit {
                    Label(model.sessionLimitMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }

                if model.options.isWorking {
                    HStack {
                        Spacer()
                        ProgressView("Loading images...")
                        Spacer()
                    }
                    .padding()
                } else {
                    Picker("", selection: selectedTabBinding) {
                        Text("Standard").tag(0)
                        Text("Advanced").tag(1)
                        if headlessModel != nil {
                            Text("Headless").tag(2)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: headlessModel != nil ? 280 : 200)
                    .help("Next tab: ⌃⇥. The one before: ⌃⇧⇥.")
                    .background { tabKeys }

                    if selectedTab == 0 {
                        standardForm
                    } else if selectedTab == 1 {
                        advancedForm
                    } else if selectedTab == 2, let hm = headlessModel {
                        headlessForm(hm)
                    }
                }

                // Why the launch did not go, else why the choices did not load
                // (that one with Try Again).
                if let problem = model.launchPhase.problem {
                    InlineErrorLabel(message: problem.message)
                } else {
                    ProblemView(problem: model.options.problem,
                                retry: { Task { await model.loadImagesAndContext() } }, compact: true)
                }
            }
        }
        .uiPresented("Launch Progress", .sheet, isPresented: $showLaunchProgress)
        .sheet(isPresented: $showLaunchProgress, onDismiss: {
            guard model.launchSuccess else { return }    // A failed launch keeps the form, to put right.
            model.savePendingRecentLaunch()
            // The form closes once its progress window is gone, a moment
            // after: two stacked sheets closed at once left the form behind
            // on the Mac, on its own when the window was minimized (handout 31).
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                onLaunched?()
            }
        }) {
            LaunchProgressSheet(model: model) { showLaunchProgress = false }
        }
        // The GPU offer as the cache has it now: Settings' Refresh Now
        // reaches an open form (plan 41).
        .onAppear { model.followOffer() }
        .onChange(of: model.cacheService?.cache?.fetchedAt) { _, _ in model.followOffer() }
        .uiPresented("Recent Launch Conflict", .alert, isPresented: $model.showRecentLaunchConflict)
        .alert(
            "Replace Recent Launch?",
            isPresented: $model.showRecentLaunchConflict
        ) {
            Button("Replace") { model.confirmRecentLaunchOverride() }
            Button("Skip", role: .cancel) { model.skipRecentLaunchSave() }
        } message: {
            Text("'\(model.pendingRecentLaunch?.name ?? "")' already exists in recent launches. Replace it?")
        }
        .uiPresented("Image Content Discovery", .sheet, isPresented: $showImageDiscovery)
        .sheet(isPresented: $showImageDiscovery) {
            if let idm = imageDiscoveryModel {
                ImageDiscoverySheet(
                    model: idm,
                    onPick: { imageID in
                        // Look the pick up across ALL session types, not
                        // just the currently-selected one: the sheet is
                        // opened against a snapshot of one type, but the
                        // Session Type picker stays live, so searching only
                        // the current type would silently no-op if the user
                        // switched it. applyImageSelection then cascades the
                        // image's own type + project + image.
                        let all = model.sessionTypes.flatMap {
                            model.images(forType: $0).values.flatMap { $0 }
                        }
                        if let match = all.first(where: { $0.id == imageID }) {
                            model.applyImageSelection(match)
                        }
                    },
                    catalogue: catalogueForCurrentTab
                )
            }
        }
    }

    /// Flatten the launch-model's per-project catalogue for the
    /// current Standard/Advanced tab's session type. The discovery
    /// sheet shows everything the user can launch *of this type*.
    private var catalogueForCurrentTab: [ParsedImage] {
        model.images(forType: model.selectedType)
            .values.flatMap { $0 }
            .sorted { $0.label < $1.label }
    }

    /// Tooltip for the magnifier icon. Static when no probes are
    /// running; adds a "(N in progress…)" suffix otherwise so the
    /// user can hover-confirm the badge count without opening the
    /// sheet.
    private func magnifierHelp(probesRunning: Int) -> String {
        if probesRunning == 0 {
            return "Discover images by installed packages"
        }
        return "Discover images by installed packages (\(probesRunning) probe\(probesRunning == 1 ? "" : "s") running in background)"
    }

    /// VoiceOver label. Same content as `magnifierHelp` but phrased
    /// for a screen-reader cadence (units explicit, no parens).
    private func magnifierAccessibilityLabel(probesRunning: Int) -> String {
        if probesRunning == 0 {
            return "Discover images by installed packages"
        }
        return "Discover images by installed packages. \(probesRunning) probe\(probesRunning == 1 ? "" : "s") running in background."
    }

    // MARK: - Headless Form (the third tab)

    @ViewBuilder
    private func headlessForm(_ hm: HeadlessLaunchModel) -> some View {
        HeadlessLaunchTabView(
            model: hm,
            imagesByProject: model.images(forType: "headless"),
            coreOptions: model.coreOptions,
            ramOptions: model.ramOptions,
            gpuOffer: model.gpuOffer,
            onLaunch: {
                Task {
                    await hm.launch()
                    if hm.launchSuccess {
                        onLaunched?()
                    }
                }
            }
        )
        if let problem = hm.launchPhase.problem {
            InlineErrorLabel(message: problem.message)
        }
        if hm.launchSuccess, !hm.lastLaunchedJobIDs.isEmpty {
            Label(hm.launchStatus, systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        }
    }

    // MARK: - Standard Form

    @ViewBuilder
    private var standardForm: some View {
        Form {
            LabeledContent("Session Type") {
                HStack(spacing: 4) {
                    Picker("", selection: $model.selectedType) {
                        ForEach(model.sessionTypes, id: \.self) { type in
                            Text(type.capitalized).tag(type)
                        }
                    }
                    .labelsHidden()
                    defaultStar(isOn: model.isSelectedSessionTypeDefault,
                                tipOn: "Current default — tap to clear",
                                tipOff: "Set as default session type") {
                        model.toggleDefaultSessionType()
                    }
                }
            }

            Picker("Registry", selection: $model.repositoryHost) {
                ForEach(model.repositories, id: \.self) { repo in
                    Text(repo).tag(repo)
                }
            }
            .disabled(model.repositories.count <= 1)

            LabeledContent("Project") {
                HStack(spacing: 4) {
                    SearchablePicker(title: "Project", selection: $model.selectedProject,
                                     options: model.projects, label: { $0 })
                    defaultStar(isOn: model.isSelectedProjectDefault,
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
                    defaultStar(isOn: model.isSelectedImageDefault,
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
        .formStyle(.grouped)
        #if os(macOS)
        .fixedSize(horizontal: false, vertical: true)
        #else
        .scrollDisabled(true)
        #endif

        HStack {
            Spacer()
            Button {
                showLaunchProgress = true
                Task { await model.launch(from: .standard) }
            } label: {
                HStack {
                    Image(systemName: "play.fill")
                    Text("Launch Session")
                }
                .padding(.horizontal, 24)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.isLaunching || model.isAtSessionLimit || model.selectedImage == nil)
            .pointable("portal.launch")
            Spacer()
        }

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

    /// Small inline star button used next to Portal default pickers.
    /// `LocalizedStringKey` tips so call-site literals hit the catalog;
    /// explicit accessibility label + value because an icon-only toggle
    /// otherwise announces nothing meaningful to VoiceOver.
    @ViewBuilder
    private func defaultStar(
        isOn: Bool,
        tipOn: LocalizedStringKey,
        tipOff: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: isOn ? "star.fill" : "star")
                .foregroundStyle(isOn ? Color.yellow : Color.secondary)
                .font(.caption)
        }
        .buttonStyle(.borderless)
        .help(isOn ? tipOn : tipOff)
        .accessibilityLabel("Save as default")
        .accessibilityValue(isOn ? Text("On") : Text("Off"))
    }

    // MARK: - Advanced Form

    @ViewBuilder
    private var advancedForm: some View {
        Form {
            LabeledContent("Session Type") {
                HStack(spacing: 4) {
                    Picker("", selection: $model.selectedType) {
                        ForEach(model.sessionTypes, id: \.self) { type in
                            Text(type.capitalized).tag(type)
                        }
                    }
                    .labelsHidden()
                    defaultStar(isOn: model.isSelectedSessionTypeDefault,
                                tipOn: "Current default — tap to clear",
                                tipOff: "Set as default session type") {
                        model.toggleDefaultSessionType()
                    }
                }
            }

            if !model.repositories.isEmpty {
                Picker("Registry", selection: $model.repositoryHost) {
                    ForEach(model.repositories, id: \.self) { repo in
                        Text(repo).tag(repo)
                    }
                }
            }

            TextField("Container Image URL", text: $model.customImageUrl)
                .textFieldStyle(.roundedBorder)

            Section("Registry Authentication (optional)") {
                TextField("Username", text: $model.repositoryUsername)
                SecureField("Secret", text: $model.repositorySecret)
            }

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
        .formStyle(.grouped)
        #if os(macOS)
        .fixedSize(horizontal: false, vertical: true)
        #else
        .scrollDisabled(true)
        #endif

        HStack {
            Spacer()
            Button {
                showLaunchProgress = true
                Task { await model.launch(from: .advanced) }
            } label: {
                HStack {
                    Image(systemName: "play.fill")
                    Text("Launch (Custom Image)")
                }
                .padding(.horizontal, 24)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.isLaunching || model.isAtSessionLimit || model.customImageUrl.isEmpty)
            Spacer()
        }
    }
}
