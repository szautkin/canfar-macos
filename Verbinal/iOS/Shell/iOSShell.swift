// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// Verbinal on iPhone and iPad: five places — Portal, FITS, Cube, Spec,
/// Compute (plans 47, 90). A tab bar on iPhone, a sidebar on iPad; one
/// selection on `AppState`, so navigation can drive either. Everything else is
/// in the menu, behind the button with the person's initials (plan 48). Signed
/// in or out (plan 49): FITS, Cube, Spec and the files on the device need no
/// account; Portal and Compute are locked until the person signs in.
struct iOSShell: View {
    @Environment(AppState.self) private var appState
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// The Portal's models: built at sign-in, dropped at sign-out.
    @State private var account: DashboardModels?
    /// Where the app opens is decided once, when the sign-in check answers.
    @State private var startChosen = false
    /// What a sheet asked for (Sign In, the welcome): it shows once that
    /// sheet has gone, since one sheet at a time can be up.
    @State private var nextSheet: AppState.ActiveSheet?
    @State private var showMenu = false
    /// The files Verbinal holds on this device (plan 48).
    @State private var library = DeviceLibrary()
    @State private var seen = PortalSeenStore()
    @State private var reminders = ExpiryReminderScheduler()
    /// The last reschedule asked for: each waits for the one before, so the
    /// newest sessions are the ones reminded of.
    @State private var rescheduling: Task<Void, Never>?
    /// Compute's runs, read back from /arc: the account's, so built at sign-in
    /// and dropped at sign-out.
    @State private var computeHistory: ComputeRunHistory?
    /// The files opened lately on this device.
    @State private var recents = iOSRecentFiles()
    /// The file open in FITS, and in Cube (plan 47 phase 3: header first).
    @State private var openedFITS: FileInspection?
    @State private var openedCube: FileInspection?
    /// Reading what a file on this device holds, to open it where it belongs.
    @State private var probe: Task<Void, Never>?
    /// Which place's Open sheet is up.
    @State private var openingFor: AppState.iOSDashboardTab?
    /// FITS shows its viewer (an image is open), not the file's page.
    @State private var fitsViewerShown = false
    /// Cube shows its viewer (a cube is open), not the file's page.
    @State private var cubeViewerShown = false
    /// A file from storage on its way down, to open in Spec once here (plan 90).
    @State private var specDownload: FileInspection?

    private var sessionFacts: [PortalAttention.SessionFacts] {
        (account?.sessions.sessions ?? []).map(\.attentionFacts)
    }

    /// What `place` may show now (plan 49).
    private func access(_ place: AppState.iOSDashboardTab) -> iOSPlaceAccess {
        .of(needsAccount: place.needsAccount, signedIn: appState.isAuthenticated,
            checking: appState.isCheckingSignIn, waitingForNetwork: appState.authAwaitingConnectivity)
    }

    var body: some View {
        Group {
            if sizeClass == .regular {
                splitView
            } else {
                tabView
            }
        }
        .sheet(isPresented: $showMenu, onDismiss: presentNextSheet) {
            iOSMenuSheet(reminders: reminders, sessions: sessionFacts, library: library, storage: account?.storage,
                         onOpen: { file in
                             showMenu = false
                             recents.add(file)
                             open(file, in: .fits)
                         },
                         onClose: closeFiles,
                         onSignIn: { nextSheet = .login; showMenu = false },
                         onShowWelcome: { nextSheet = .welcome; showMenu = false },
                         onSignOut: signOut)
        }
        .sheet(item: $openingFor, onDismiss: presentNextSheet) { place in
            iOSOpenSheet(recents: recents, files: library.store, opening: place == .spec ? .spectra : .fits,
                         onSignIn: { nextSheet = .login; openingFor = nil }) { file in open(file, in: place) }
        }
        // A file another app sent ("Open in Verbinal"): it opens in FITS.
        .onChange(of: appState.pendingFITSURL, initial: true) { _, url in
            guard let url else { return }
            appState.pendingFITSURL = nil
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let file = FileRef.device(url) else { return }
            recents.add(file)
            open(file, in: .fits)
        }
        .environment(\.iOSOpenFile, { file in
            recents.add(file)
            open(file, in: .fits)
        })
        .environment(\.iOSViewImage, { url in viewImage(url) })
        .environment(\.iOSViewCube, { url in viewCube(url) })
        .environment(\.iOSViewSpectrum, { url in viewSpectrum(url) })
        // A file from storage, down: it opens in Spec.
        .onChange(of: specDownload?.local.value) { _, url in
            guard let url else { return }
            specDownload = nil
            viewSpectrum(url)
        }
        // A reminder per running session, moved whenever the sessions change;
        // signed out, there are none.
        .onChange(of: account?.sessions.sessions ?? []) { _, _ in rescheduleReminders() }
        .task(id: appState.isAuthenticated) { await followSignIn() }
        .onChange(of: appState.isCheckingSignIn, initial: true) { _, _ in chooseStart() }
    }

    private func browser() -> VOSpaceBrowserService {
        VOSpaceBrowserService(network: appState.network, endpoints: appState.liveEndpoints)
    }

    /// Opens `file` in a place, header first, and shows that place. Spec, and
    /// a table from anywhere, opens it in Spec (plan 90).
    private func open(_ file: FileRef, in place: AppState.iOSDashboardTab) {
        // A file asked for now is not to be taken over by one read earlier.
        probe?.cancel()
        if place == .spec || iOSSpecFiles.isTable(name: file.name) {
            openSpectrum(file)
            return
        }
        let inspection = FileInspection(file: file, storage: browser(), username: appState.username,
                                        files: library.store)
        appState.iOSDashboardTab = place == .cube ? .cube : .fits
        // On this device already: straight to the image, the cube or the
        // spectrum, whichever it is; from storage, its page first.
        if let local = inspection.local.value {
            probe = Task {
                let content = await AppState.fitsContent(local)
                guard !Task.isCancelled else { return }
                // Only now is it known whose page this file is.
                switch content {
                case .cube:
                    openedCube = inspection
                    viewCube(local)
                case .spectrum:
                    viewSpectrum(local)
                default:
                    openedFITS = inspection
                    viewImage(local)
                }
            }
        } else if place == .cube {
            openedCube = inspection
            cubeViewerShown = false
        } else {
            openedFITS = inspection
            fitsViewerShown = false
        }
    }

    /// Shows a local cube in the cube viewer: the tab that has it, the empty
    /// first tab, or a new one.
    private func viewCube(_ url: URL) {
        let host = appState.cubeTabHost
        appState.iOSDashboardTab = .cube
        cubeViewerShown = true
        if let index = host.tabs.firstIndex(where: { $0.fileURL == url }) {
            host.activeTabIndex = index
        } else if let index = host.tabs.firstIndex(where: { !$0.hasData && !$0.document.state.isOpening }) {
            host.activeTabIndex = index
            // The tab itself: tabs can close before the task runs.
            let tab = host.tabs[index]
            Task { await tab.open(url: url) }
        } else {
            Task { _ = await host.openNewTab(url: url) }
        }
    }

    /// Opens `file` in Spec: at once when it is on this device; from storage,
    /// once it has come down, the download on show with Cancel.
    private func openSpectrum(_ file: FileRef) {
        appState.iOSDashboardTab = .spec
        specDownload?.cancelDownload()
        let inspection = FileInspection(file: file, storage: browser(), username: appState.username,
                                        files: library.store)
        if let local = inspection.local.value {
            specDownload = nil
            viewSpectrum(local)
        } else {
            specDownload = inspection
            inspection.download()
        }
    }

    /// Shows a local file in Spec. One that holds an image, not a spectrum,
    /// goes to FITS; photometry is the Mac's (plan 90 D2).
    private func viewSpectrum(_ url: URL) {
        appState.iOSDashboardTab = .spec
        let model = appState.specViewer
        Task {
            switch await model.openItem(url) {
            case .image(let image)?:
                model.close(image.id)
                viewImage(url)
            case .photometry(let table)?:
                model.close(table.id)
                model.document.send(.begin)
                model.document.send(.failed(Problem(.refused, String(localized: "\(url.lastPathComponent) is a photometry table: Spec shows spectra. Photometry opens in Spec Viewer on the Mac."), retry: false)))
            default:
                break
            }
        }
    }

    /// Shows a local FITS file in the viewer: its own tab, or the one it has.
    private func viewImage(_ url: URL) {
        let host = appState.fitsTabHost
        appState.iOSDashboardTab = .fits
        fitsViewerShown = true
        if let index = host.tabs.firstIndex(where: { $0.fileURL == url }) {
            host.activeTabIndex = index
        } else {
            Task { _ = await host.openNewTab(url: url) }
        }
    }

    private func rescheduleReminders() {
        let facts = sessionFacts
        let previous = rescheduling
        rescheduling = Task {
            await previous?.value
            await reminders.reschedule(facts)
        }
    }

    // MARK: - iPhone

    private var tabView: some View {
        TabView(selection: Bindable(appState).iOSDashboardTab) {
            ForEach(AppState.iOSDashboardTab.allCases) { place in
                NavigationStack {
                    content(for: place)
                        .toolbar { menuItem }
                }
                .tabItem { placeLabel(place) }
                .tag(place)
            }
        }
    }

    // MARK: - iPad

    private var splitView: some View {
        NavigationSplitView {
            List(selection: sidebarSelection) {
                ForEach(AppState.iOSDashboardTab.allCases) { place in
                    NavigationLink(value: place) {
                        placeLabel(place)
                            .foregroundStyle(access(place).showsLock ? .secondary : .primary)
                    }
                }
            }
            .navigationTitle("Verbinal")
            .toolbar { menuItem }
        } detail: {
            NavigationStack {
                content(for: appState.iOSDashboardTab)
            }
        }
    }

    private var sidebarSelection: Binding<AppState.iOSDashboardTab?> {
        Binding(
            get: { appState.iOSDashboardTab },
            set: { if let place = $0 { appState.iOSDashboardTab = place } }
        )
    }

    /// A place's name and icon; locked, the icon is grey with a lock, and
    /// VoiceOver says so. A tab item takes a plain label: the spoken words
    /// ride on its Text, whose accessibilityLabel is a Text too.
    private func placeLabel(_ place: AppState.iOSDashboardTab) -> some View {
        let locked = access(place).showsLock
        let title = locked
            ? Text(place.title).accessibilityLabel(Text(place.title) + Text(verbatim: ", ") + Text("Locked: sign in to use it"))
            : Text(place.title)
        return Label { title } icon: { place.image(locked: locked) }
    }

    private var menuItem: some SwiftUI.ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            iOSMenuButton { showMenu = true }
        }
    }

    // MARK: - The places

    @ViewBuilder
    private func content(for place: AppState.iOSDashboardTab) -> some View {
        let access = access(place)
        if access.isLocked {
            iOSLockedPlace(place: place, access: access)
        } else {
            unlocked(place)
        }
    }

    @ViewBuilder
    private func unlocked(_ place: AppState.iOSDashboardTab) -> some View {
        switch place {
        case .portal:
            if let account {
                iOSPortalView(
                    sessions: account.sessions,
                    launchModel: account.launch,
                    platformLoad: account.platformLoad,
                    storage: account.storage,
                    seen: seen,
                    onRescheduleReminders: rescheduleReminders,
                    onOpenCompute: { appState.iOSDashboardTab = .compute })
            } else {
                ProgressView()
            }
        case .fits:
            if fitsViewerShown, !appState.fitsTabHost.tabs.isEmpty {
                iOSFITSViewer(host: appState.fitsTabHost,
                              onOpen: { openingFor = .fits },
                              onShowFile: { fitsViewerShown = false },
                              onClosedAll: {
                                  fitsViewerShown = false
                                  openedFITS = nil
                              })
            } else {
                opened(openedFITS, place: .fits, empty: "No Image Open", icon: "photo",
                       description: "The FITS images you open to review appear here.")
            }
        case .cube:
            if cubeViewerShown, appState.cubeTabHost.tabs.contains(where: { $0.hasData || $0.document.state.isOpening }) {
                iOSCubeViewer(host: appState.cubeTabHost,
                              onOpen: { openingFor = .cube },
                              onShowFile: { cubeViewerShown = false },
                              onClosedAll: {
                                  cubeViewerShown = false
                                  openedCube = nil
                              })
            } else {
                opened(openedCube, place: .cube, empty: "No Cube Open", icon: "cube",
                       description: "The data cubes you open to review appear here.")
            }
        case .spec:
            iOSSpecViewer(model: appState.specViewer, download: specDownload,
                          onOpen: { openingFor = .spec },
                          onCancelDownload: {
                              specDownload?.cancelDownload()
                              specDownload = nil
                          })
        case .compute:
            if let computeHistory {
                iOSComputeView(model: appState.remoteComputeModel, history: computeHistory)
            } else {
                ProgressView()
            }
        }
    }
}

extension iOSShell {
    /// A place's opened file, header first, or how to open one.
    @ViewBuilder
    func opened(_ inspection: FileInspection?, place: AppState.iOSDashboardTab, empty: LocalizedStringKey,
                icon: String, description: LocalizedStringKey) -> some View {
        Group {
            if let inspection {
                iOSFileView(inspection: inspection)
                    .id(inspection.id)
            } else {
                ContentUnavailableView {
                    Label(empty, systemImage: icon)
                } description: {
                    Text(description)
                } actions: {
                    Button("Open…") { openingFor = place }
                        .buttonStyle(.borderedProminent)
                }
                .navigationTitle(place.title)
            }
        }
        .toolbar {
            if inspection != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { openingFor = place } label: { Label("Open…", systemImage: "folder") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { closePage(place) } label: { Label("Close", systemImage: "xmark") }
                }
            }
        }
    }
}

extension iOSShell {
    /// The account's models follow the sign-in: built and loaded when the
    /// person signs in, dropped when they sign out or the session expires —
    /// FITS and Cube go on either way (plan 49).
    func followSignIn() async {
        guard appState.isAuthenticated else {
            account = nil
            computeHistory = nil
            // A file still on its way from the account's storage is not opened.
            specDownload?.cancelDownload()
            specDownload = nil
            return
        }
        guard account == nil else { return }
        let appState = appState
        computeHistory = ComputeRunHistory(files: browser(),
                                           username: { [weak appState] in appState?.username ?? "" })
        let models = DashboardModels(appState: appState)
        account = models
        await models.load(username: appState.username)
    }

    /// Where the app opens, once the sign-in check has answered: on Portal
    /// signed in or waiting for the network to check; signed out, on FITS (D2).
    func chooseStart() {
        guard !startChosen, !appState.isCheckingSignIn else { return }
        startChosen = true
        if access(appState.iOSDashboardTab) == .locked { appState.iOSDashboardTab = .fits }
    }

    /// What a sheet asked for, once that sheet has gone.
    func presentNextSheet() {
        guard let next = nextSheet else { return }
        nextSheet = nil
        appState.activeSheet = next
    }

    /// Sign Out, from the menu: the app stays, on FITS when the place shown
    /// needs the account; with `deleteDownloads`, the storage copies go too (D3).
    func signOut(deleteDownloads: Bool) {
        showMenu = false
        if appState.iOSDashboardTab.needsAccount { appState.iOSDashboardTab = .fits }
        Task {
            if deleteDownloads { await library.clearDownloads(closing: closeFiles) }
            await appState.logout()
        }
    }

    /// Closes a file's page; an image or cube it shows stays open in its viewer.
    func closePage(_ place: AppState.iOSDashboardTab) {
        if place == .cube { openedCube = nil } else { openedFITS = nil }
    }

    /// Before files on this device go (plan 48): the viewer tabs showing
    /// them close, and a page that had one forgets it — a storage file's
    /// page stays, since storage still has it.
    func closeFiles(_ urls: [URL]) {
        let gone = Set(urls.map { $0.resolvingSymlinksInPath().path })
        let isGone: (URL?) -> Bool = { url in url.map { gone.contains($0.resolvingSymlinksInPath().path) } ?? false }

        let fits = appState.fitsTabHost
        for index in fits.tabs.indices.reversed() where isGone(fits.tabs[index].fileURL) {
            fits.closeTab(at: index)
        }
        if fits.tabs.isEmpty { fitsViewerShown = false }

        let cubes = appState.cubeTabHost
        for index in cubes.tabs.indices.reversed() where isGone(cubes.tabs[index].fileURL) {
            cubes.closeTab(at: index)
        }
        if !cubes.tabs.contains(where: { $0.hasData || $0.document.state.isOpening }) { cubeViewerShown = false }

        for (inspection, place) in [(openedFITS, AppState.iOSDashboardTab.fits), (openedCube, .cube)] {
            guard let inspection, isGone(inspection.local.value) else { continue }
            if inspection.file.isRemote { inspection.forgetLocal() } else { closePage(place) }
        }

        // Spec's spectra of those files close; one from storage can be opened again.
        let spec = appState.specViewer
        for source in spec.sources where isGone(source.url) {
            spec.close(source.id)
        }

        // A device file that goes leaves Recent too; a storage file stays there.
        for file in recents.items where isGone(file.deviceURL()) {
            recents.remove(file)
        }
    }
}

/// Opens a file in FITS from anywhere below the shell — a Compute run's output.
private struct iOSOpenFileKey: EnvironmentKey {
    static let defaultValue: @MainActor (FileRef) -> Void = { _ in }
}

/// Shows a local FITS file in the viewer, from a file's page.
private struct iOSViewImageKey: EnvironmentKey {
    static let defaultValue: @MainActor (URL) -> Void = { _ in }
}

/// Shows a local cube in the cube viewer, from a file's page.
private struct iOSViewCubeKey: EnvironmentKey {
    static let defaultValue: @MainActor (URL) -> Void = { _ in }
}

/// Shows a local spectrum in Spec, from a file's page (plan 90).
private struct iOSViewSpectrumKey: EnvironmentKey {
    static let defaultValue: @MainActor (URL) -> Void = { _ in }
}

extension EnvironmentValues {
    var iOSOpenFile: @MainActor (FileRef) -> Void {
        get { self[iOSOpenFileKey.self] }
        set { self[iOSOpenFileKey.self] = newValue }
    }

    var iOSViewImage: @MainActor (URL) -> Void {
        get { self[iOSViewImageKey.self] }
        set { self[iOSViewImageKey.self] = newValue }
    }

    var iOSViewCube: @MainActor (URL) -> Void {
        get { self[iOSViewCubeKey.self] }
        set { self[iOSViewCubeKey.self] = newValue }
    }

    var iOSViewSpectrum: @MainActor (URL) -> Void {
        get { self[iOSViewSpectrumKey.self] }
        set { self[iOSViewSpectrumKey.self] = newValue }
    }
}

extension AppState.iOSDashboardTab {
    var title: LocalizedStringKey {
        switch self {
        case .portal: return "Portal"
        case .fits: return "FITS"
        case .cube: return "Cube"
        case .spec: return "Spec"
        case .compute: return "Compute"
        }
    }

    var icon: String {
        switch self {
        case .portal: return "rectangle.stack"
        case .fits: return "photo"
        case .cube: return "cube"
        case .spec: return "chart.xyaxis.line"
        case .compute: return "terminal"
        }
    }
}
