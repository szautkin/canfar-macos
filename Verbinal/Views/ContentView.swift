// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) var appState
    @Environment(\.scenePhase) private var scenePhase
    /// Read once here — the only place that can — and mirrored into
    /// `AppState.reduceMotion` so the navigation methods (which can fire
    /// from non-view contexts) honour the guard. Also selects the
    /// mode-switch and Terms-gate transitions below.
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif
    @State var showAbout = false
    /// First-launch Terms-of-Use acceptance gate; blocks the app until accepted.
    /// Given, never made here: the app's one (`VerbinalApp`), shared by its
    /// windows, or a test's own — made here, it read this Mac's defaults, and
    /// every test that hosts this view saw the app only because this Mac had
    /// accepted.
    let legal: LegalAgreementService

    init(legal: LegalAgreementService) {
        self.legal = legal
    }
    /// One-shot first-run Welcome card (B2; on iOS too, plan 50). Mirrors the
    /// legal one-shot (`LegalAgreementService.acceptedVersion`): the stored
    /// value is the Welcome version last seen; the card shows once when it
    /// trails `WelcomePreferences.currentVersion`, and the card stamps it.
    /// Shown only AFTER the Terms gate dismisses — it never alters the
    /// gate's blocking contract, it just appears once the gate is gone.
    @AppStorage(WelcomePreferences.seenVersionKey) private var welcomeSeenVersion = 0
    #if os(macOS)
    /// App-owned (hoisted onto `AppState` so the search-control agent
    /// tools steer the same live instance the UI renders). Mac only, like
    /// Search and Research (plan 47 0.9).
    private var searchModel: SearchFormModel { appState.searchModel }
    private var researchModel: ResearchModel { appState.researchModel }
    // The Storage browser and the file browser panel are Mac screens (their
    // views stay out of the iOS target). The shell that hosts the browser
    // column is macOS-only — iOS routes Storage to a placeholder.
    @State private var storageBrowserModel: StorageBrowserModel?
    @State private var fileBrowserModel = FileBrowserModel()

    private struct ViewerChoiceItem: Identifiable {
        let url: URL
        var id: String { url.path }
    }

    private var viewerChoiceItem: Binding<ViewerChoiceItem?> {
        Binding(
            get: {
                appState.pendingViewerChoiceURL.map { ViewerChoiceItem(url: $0) }
            },
            set: { newValue in
                appState.pendingViewerChoiceURL = newValue?.url
            }
        )
    }

    private func initResearchModel() {
        researchModel.onOpenFile = { [weak appState] url, viewer in
            appState?.open(url, in: viewer)
        }
    }
    #endif

    var body: some View {
        ZStack {
            #if os(macOS)
            SettingsOpener()
            #endif
            HStack(spacing: 0) {
                #if os(macOS)
                if appState.fileBrowserShown {
                    FileBrowserPanel(model: fileBrowserModel) { url in
                        handleFileOpen(url)
                    }
                    .frame(width: 260)
                    Divider()
                }
                #endif

                mainContent
            }
            .modifier(UnderTheGate(gated: !legal.hasAcceptedCurrent))

            // Global agent-activity snackbar — floats above every mode
            // (hosted here, not on `modeBody`, so it survives mode
            // cross-fades). Sits below the legal gate's zIndex so the
            // Terms wall still covers it at first launch.
            #if os(macOS)
            AgentActivitySnackbar(live: appState.agentsService.liveActivity)
                .zIndex(0.5)
                .modifier(UnderTheGate(gated: !legal.hasAcceptedCurrent))
            #endif

            // Block all app interaction behind the Terms gate until accepted.
            // The EXIT fades (the gate's accept buttons flip `hasAcceptedCurrent`
            // inside `withAppAnimation`, driving this `.transition`); the
            // APPEARANCE stays instant — at launch the gate is the initial
            // render with no enclosing transaction, so it blocks immediately.
            // Under Reduce Motion `.appFade` is still a plain cross-fade and the
            // animated flip is nil'd, so the exit is instant too.
            if !legal.hasAcceptedCurrent {
                LegalAgreementGate(service: legal)
                    .transition(.appFade)
                    .zIndex(1)
            }
        }
        // App-wide presenters live on the root ZStack — NOT on the transitioning
        // `modeBody` — so the single sheet host stays mounted across mode
        // cross-fades and never re-presents mid-transition. (Previously these
        // sat on `mainContent`; with the chrome hoist the body now transitions,
        // so the presenters must hang above it on a stable parent.)
        // Single sheet presenter — SwiftUI's .sheet has a one-at-a-time limitation,
        // so we drive all (login, about, export, agentProposals) through one
        // enum-based modifier. This prevents silent sheet drops when two triggers
        // fire in the same tick.
        .uiPresented(appState.activeSheet?.title ?? "Sheet", .sheet, item: Bindable(appState).activeSheet)
        .sheet(item: Bindable(appState).activeSheet) { sheet in
            switch sheet {
            case .login:
                LoginSheet()
            case .about:
                AboutSheet()
            case .export:
                #if os(macOS)
                globalExportDialog
                #else
                EmptyView()
                #endif
            case .agentProposals:
                #if os(macOS)
                ProposalStripSheet()
                    .environment(appState)
                #else
                EmptyView()
                #endif
            case .features:
                #if os(macOS)
                FeaturesSheet()
                    .environment(appState)
                #else
                EmptyView()
                #endif
            case .welcome:
                #if os(macOS)
                WelcomeSheet()
                    .environment(appState)
                #else
                iOSWelcomeSheet()
                #endif
            case .mcpSetupWizard:
                #if os(macOS)
                MCPSetupWizard()
                    .environment(appState)
                #else
                EmptyView()
                #endif
            }
        }
        #if os(macOS)
        .uiPresented("Open As", .sheet, item: viewerChoiceItem)
        .sheet(item: viewerChoiceItem) { item in
            ViewerChoiceSheet(url: item.url)
                .environment(appState)
        }
        .uiPresented("Cut Out", .sheet, item: Bindable(appState).cutoutEditor)
        .sheet(item: Bindable(appState).cutoutEditor) { editor in
            CutoutEditorView(model: editor) { spec in
                Task { await appState.researchModel.downloadCutout(of: editor.details, spec) }
            }
        }
        #endif
        .task {
            #if os(macOS)
            initResearchModel()
            #endif
            await appState.initialize()
        }
        #if os(macOS)
        // Storage at a folder — Remote Compute's "Open folder in Storage"
        // and `show_storage_folder`. The model is this view's, so it is applied here.
        .task(id: appState.storageFolderRequest) {
            guard let request = appState.storageFolderRequest else { return }
            appState.storageFolderRequest = nil
            initStorageModel()
            await storageBrowserModel?.show(request.path)
        }
        #endif
        #if os(macOS)
        .task(id: appState.pendingSearchCoordinate) {
            guard let coord = appState.pendingSearchCoordinate else { return }
            appState.pendingSearchCoordinate = nil
            searchModel.setSearchCoordinates(ra: coord.ra, dec: coord.dec)
        }
        // `load_saved_search` bridge — same shape as the coordinate bridge
        // above: the agent stamps a pending load, we apply it to the live
        // form/editor here (the only place that owns `searchModel`).
        .task(id: appState.pendingSearchLoad) {
            guard let load = appState.pendingSearchLoad else { return }
            appState.pendingSearchLoad = nil
            switch load.kind {
            case .snapshot(let snapshot):
                // loadFromSnapshot selects the form tab itself.
                searchModel.loadFromSnapshot(snapshot)
            case .adql(let adql):
                searchModel.resultsModel.adqlQuery = adql
                searchModel.selectedTab = .adql
            }
        }
        #endif
        // Bridge local `showAbout` binding (used by toolbars) to the unified
        // activeSheet on AppState. When toolbars set `showAbout = true`, we
        // route it to `activeSheet = .about` and reset the local flag.
        .onChange(of: showAbout) { _, newValue in
            if newValue {
                appState.activeSheet = .about
                showAbout = false
            }
        }
        // Resume a connectivity-deferred sign-in as soon as the network
        // path recovers (launch while offline parks the auth check instead
        // of hanging on the spinner).
        .onChange(of: appState.networkPath.changeCount) { _, _ in
            appState.networkPathDidChange()
        }
        // Back in front: a sign-in that ended meanwhile asks at once.
        .onChange(of: scenePhase) { _, phase in if phase == .active { appState.appDidBecomeActive() } }
        // Mirror the environment Reduce-Motion flag into AppState so the
        // navigation methods can consult it from non-view contexts.
        .onAppear {
            appState.reduceMotion = reduceMotion
            #if os(macOS)
            // How a closed main window comes back, for open_ui `Main Window`.
            let openWindow = openWindow
            appState.appWindows?.openMain = { openWindow(id: AppWindows.mainID) }
            #endif
        }
        .onChange(of: reduceMotion) { _, newValue in
            appState.reduceMotion = newValue
        }
        // B2 — first-run Welcome card. Present once the Terms gate has been
        // accepted (so it never competes with or weakens the blocking gate)
        // and the current Welcome version hasn't been seen. Fired both at
        // launch (returning users who already accepted Terms) and on the
        // accept transition (true first launch), guarded by `maybeShowWelcome`.
        .onAppear { maybeShowWelcome() }
        .onChange(of: legal.hasAcceptedCurrent) { _, accepted in
            if accepted { maybeShowWelcome() }
        }
    }

    /// Present the first-run Welcome card by `WelcomePreferences.shouldShow`:
    /// the Terms accepted, the current version not seen, no other sheet up
    /// (the single-sheet host can show only one — don't stomp login/export).
    private func maybeShowWelcome() {
        guard WelcomePreferences.shouldShow(seenVersion: welcomeSeenVersion, termsAccepted: legal.hasAcceptedCurrent,
                                            sheetUp: appState.activeSheet != nil) else { return }
        appState.activeSheet = .welcome
    }

    @ViewBuilder
    private var mainContent: some View {
        #if os(macOS)
        // CHROME HOIST (macOS): the mode toolbar + Divider live OUT here so the
        // window chrome PERSISTS across the mode cross-fade — only `modeBody`
        // transitions. Previously each per-mode `VStack { toolbar; Divider; body }`
        // re-mounted the whole title bar on every switch, flashing the chrome
        // through the fade and undercutting it. The toolbar now stays put and
        // its title cross-fades in place (`hoistedModeToolbar`).
        //
        // The launch auth check does NOT gate this view: the landing renders
        // immediately (most tiles need no auth), the landing toolbar shows a
        // spinner + "Validating session…" while the check runs, and the
        // auth-gated tiles stay locked until it lands. The old full-screen
        // "Checking authentication…" interstitial blocked the whole app on
        // one network round-trip.
        VStack(spacing: 0) {
            // Every screen has its toolbar — the signed-out Portal and
            // Storage too — so Pending, where proposals wait for the person, is
            // always one click away (plan 17 U1).
            hoistedModeToolbar
            Divider()
            modeBody
            // What the app is doing, whatever the mode, and who is connected (plan 52 C4).
            Divider()
            HStack(spacing: 0) {
                ActivityBar(registry: appState.tasks)
                ConnectedAssistantsButton()
            }
        }
        #else
        modeBody
        #endif
    }

    #if os(macOS)
    /// The persistent macOS mode toolbar, chosen by `currentMode`. It lives
    /// above the transitioning `modeBody` so it does NOT fade with the body;
    /// only the title text cross-fades in place (each `make…Toolbar` renders a
    /// title `Text`, and switching the toolbar variant animates under the
    /// enclosing `withAppAnimation(AppMotion.screen)` transaction). Landing and
    /// Portal keep their distinct toolbars (account menu, file-browser button);
    /// the rest share the generic back-arrow mode toolbar.
    @ViewBuilder
    private var hoistedModeToolbar: some View {
        switch appState.currentMode {
        case .landing:
            makeLandingToolbar(showAbout: $showAbout)
        case .portal:
            makePortalToolbar(showAbout: $showAbout)
        case .search:
            // Titles are plain Strings rendered via Text(title) — they must
            // go through String(localized:) or the chrome stays English
            // under a French language override (Storage → Stockage, etc.).
            makeModeToolbar(title: String(localized: "Search"), showAbout: $showAbout)
        case .research:
            makeModeToolbar(title: String(localized: "Research"), showAbout: $showAbout)
        case .storage:
            makeModeToolbar(title: String(localized: "Storage"), showAbout: $showAbout)
        case .fitsViewer:
            makeModeToolbar(title: String(localized: "FITS Viewer"), showAbout: $showAbout)
        case .cubeViewer:
            makeModeToolbar(title: String(localized: "Cube Viewer"), showAbout: $showAbout)
        case .specViewer:
            makeModeToolbar(title: String(localized: "Spec Viewer"), showAbout: $showAbout)
        case .aiGuide:
            makeModeToolbar(title: String(localized: "AI Guide"), showAbout: $showAbout)
        case .remoteCompute:
            makeModeToolbar(title: String(localized: "Remote Compute"), showAbout: $showAbout)
        case .workflows:
            makeModeToolbar(title: String(localized: "Wf_PageTitle"), showAbout: $showAbout)
        }
    }
    #endif

    /// The transitioning body — everything BELOW the persistent macOS chrome.
    /// On iOS this is the whole screen (no hoisted toolbar). The mode-switch
    /// transition lives here, keyed on the mode VALUE (never `.id`, which would
    /// rebuild the subtree and re-fire `.task`/`loadData`, landing the fade on a
    /// spinner). The transaction is supplied by `withAppAnimation(AppMotion.screen)`
    /// inside `navigateTo`/`navigateBack`. Under Reduce Motion the call-site
    /// animation is nil'd and we fall back to pure opacity (no scale "breathing",
    /// no slide) for vestibular safety.
    @ViewBuilder
    private var modeBody: some View {
        Group {
            switch appState.currentMode {
            case .landing:
                landingBody
            case .search:
                #if os(macOS)
                searchBody
                #else
                iOSMacOnlyPlaceholder(feature: "Search")
                #endif
            case .portal:
                portalBody
            case .research:
                #if os(macOS)
                researchBody
                #else
                iOSMacOnlyPlaceholder(feature: "Research")
                #endif
            case .storage:
                #if os(macOS)
                storageBody
                #else
                iOSMacOnlyPlaceholder(feature: "Storage")
                #endif
            case .fitsViewer:
                #if os(macOS)
                fitsViewerBody
                #else
                iOSMacOnlyPlaceholder(feature: "FITS Viewer")
                #endif
            case .cubeViewer:
                #if os(macOS)
                cubeViewerBody
                #else
                iOSMacOnlyPlaceholder(feature: "Cube Viewer")
                #endif
            case .specViewer:
                #if os(macOS)
                SpecViewerRootView()
                #else
                iOSMacOnlyPlaceholder(feature: "Spec Viewer")
                #endif
            case .aiGuide:
                #if os(macOS)
                aiGuideBody
                #else
                iOSMacOnlyPlaceholder(feature: "AI Guide")
                #endif
            case .workflows:
                #if os(macOS)
                WorkflowsView()
                #else
                iOSMacOnlyPlaceholder(feature: "Workflows")
                #endif
            case .remoteCompute:
                #if os(macOS)
                remoteComputeBody
                #else
                iOSMacOnlyPlaceholder(feature: "Remote Compute")
                #endif
            }
        }
        .transition(modeTransition)
    }

    /// macOS = subtle cross-fade (± ≤1.5% scale); iOS = directional slide keyed
    /// on `appState.navDirection`. Reduce Motion collapses both to pure opacity.
    private var modeTransition: AnyTransition {
        if reduceMotion { return .appFade }
        #if os(macOS)
        return .appScreen
        #else
        return .appScreenDirectional(forward: appState.navDirection == .forward)
        #endif
    }

    #if os(macOS)
    /// Global export dialog — can be opened via ⌘⇧E from anywhere in the app.
    /// Exposes whichever modules are currently populated.
    private var globalExportDialog: some View {
        ExportDialogView(
            availableModules: buildGlobalExportModules(),
            exportService: researchModel.exportService,
            onVOSpaceUpload: { bundleURL in
                let vospace = VOSpaceBrowserService(
                    network: appState.network, endpoints: appState.liveEndpoints)
                return try await researchModel.exportService.uploadBundleToVOSpace(
                    bundleURL: bundleURL,
                    vospace: vospace,
                    username: appState.username
                )
            },
            canUploadToVOSpace: appState.isAuthenticated && !appState.username.isEmpty,
            onComplete: { url in
                let summary = ResearchExporter.itemCountLabel(
                    observations: researchModel.observationStore.observations.count,
                    notes: researchModel.noteStore.notes.count
                )
                NotificationService.sendExportCompleted(
                    bundleName: url.lastPathComponent,
                    moduleSummary: summary
                )
            }
        )
    }

    private func buildGlobalExportModules() -> [ExportDialogView.ModuleSelection] {
        var modules: [ExportDialogView.ModuleSelection] = []

        modules.append(
            ExportDialogView.ModuleSelection(
                moduleID: "research",
                displayName: "Research",
                itemCountLabel: ResearchExporter.itemCountLabel(
                    observations: researchModel.observationStore.observations.count,
                    notes: researchModel.noteStore.notes.count
                ),
                module: ResearchExporter(
                    observationStore: researchModel.observationStore,
                    noteStore: researchModel.noteStore
                ),
                isEnabled: true
            )
        )

        let saved = searchModel.savedQueryStore.queries.count
        let recent = searchModel.recentSearchStore.searches.count
        let searchLabel: String
        if saved == 0 && recent == 0 {
            searchLabel = "empty"
        } else {
            searchLabel = "\(saved) saved, \(recent) recent"
        }
        modules.append(
            ExportDialogView.ModuleSelection(
                moduleID: "search",
                displayName: "Search",
                itemCountLabel: searchLabel,
                module: SearchExporter(
                    savedQueryStore: searchModel.savedQueryStore,
                    recentSearchStore: searchModel.recentSearchStore
                ),
                isEnabled: false
            )
        )

        return modules
    }
    #endif

    // MARK: - Landing

    @ViewBuilder
    private var landingBody: some View {
        #if os(macOS)
        LandingView()
        #else
        // iOS doesn't use the mode-card Mac landing: its home is the shell,
        // signed in or out (plan 49). FITS, Cube and the files on the device
        // need no account; the shell locks Portal and Compute until sign-in.
        iOSShell()
        #endif
    }

    // MARK: - Search and Research (Mac only, plan 47 0.9)

    #if os(macOS)
    private var searchBody: some View {
        SearchRootView(searchModel: searchModel, researchModel: researchModel)
    }

    private var researchBody: some View {
        ResearchRootView(researchModel: researchModel, searchModel: searchModel)
    }
    #endif

    // MARK: - FITS Viewer & Storage (macOS-only — types live in excluded dirs)

    #if os(macOS)
    @ViewBuilder
    private var fitsViewerBody: some View {
        FITSViewerRootView()
            // Empty-state ContentUnavailableView reports its natural content
            // size (~200pt). Without this the body wouldn't fill the area below
            // the persistent toolbar, leaving the divider floating mid-window.
            // Forcing the body to fill keeps it pinned just under the chrome.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Cube Viewer — a sibling of the FITS viewer (its own mode/tile), not nested
    /// inside it. Reuses VerbinalKit rendering but is a fully separate module.
    @ViewBuilder
    private var cubeViewerBody: some View {
        CubeViewerRootView()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var aiGuideBody: some View {
        AIGuideView()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var storageBody: some View {
        if appState.isAuthenticated {
            if let model = storageBrowserModel {
                StorageBrowserRootView(model: model)
            } else {
                ProgressView("Loading...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .task { initStorageModel() }
            }
        } else {
            loginRequiredView(for: .storage)
        }
    }
    #endif

    #if os(macOS)
    @ViewBuilder
    private var remoteComputeBody: some View {
        if appState.isAuthenticated {
            RemoteComputeView(model: appState.remoteComputeModel)
        } else {
            loginRequiredView(for: .remoteCompute)
        }
    }
    #endif

    // MARK: - Portal

    @ViewBuilder
    private var portalBody: some View {
        if appState.isAuthenticated {
            AuthenticatedRootView()
        } else {
            loginRequiredView(for: .portal)
        }
    }

    // MARK: - Login Required (shared)

    private func loginRequiredView(for mode: AppMode) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "lock.circle")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("Login Required")
                .font(.title2)
            Text("Sign in to continue.")
                .foregroundStyle(.secondary)
            #if os(iOS)
            // Offline at launch with a stored session: why, and the retry
            // (the Mac's landing banner). The sign-in resumes by itself when
            // the network returns.
            if appState.authAwaitingConnectivity {
                Label(appState.statusMessage, systemImage: "wifi.slash")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                Button("Try Again") {
                    Task { await appState.initialize() }
                }
                .buttonStyle(.bordered)
            }
            #endif
            HStack(spacing: 12) {
                // iOS: the signed-out landing is the first screen, with no
                // screen to go back to, and an iOS app never offers to quit.
                #if os(macOS)
                Button("Back") { appState.navigateBack() }
                    .buttonStyle(.bordered)
                #endif
                Button("Login") {
                    appState.showLoginSheet = true
                    appState.pendingModeAfterLogin = mode
                }
                .buttonStyle(.borderedProminent)
            }
            // Size the row to its buttons and keep each label on one line —
            // otherwise a width-constrained container squishes the prominent
            // button toward square, wrapping "Login" to "Lo-gin" and rendering
            // the automatic capsule as a circle.
            .controlSize(.large)
            .lineLimit(1)
            .fixedSize()
            Spacer()
            #if os(iOS)
            Button("About Verbinal") { appState.activeSheet = .about }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .padding(.bottom, 24)
            #endif
        }
    }

    // MARK: - Helpers

    #if os(macOS)
    private func initStorageModel() {
        guard storageBrowserModel == nil, !appState.username.isEmpty else { return }
        let model = StorageBrowserModel(
            service: VOSpaceBrowserService(
                network: appState.network, endpoints: appState.liveEndpoints),
            username: appState.username
        )
        model.onOpenFile = { [weak appState] url, viewer in
            if viewer != nil || FileHelper.isFITS(url.pathExtension.lowercased()) { appState?.open(url, in: viewer) } else { NSWorkspace.shared.open(url) }
        }
        storageBrowserModel = model
    }

    private func handleFileOpen(_ url: URL) {
        if FileHelper.isFITS(url.pathExtension.lowercased()) { appState.open(url) } else { NSWorkspace.shared.open(url) }
    }
    #endif
}
