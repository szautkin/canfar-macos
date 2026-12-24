// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
#if os(iOS)
import UserNotifications
#endif

// Entry point lives in `VerbinalMain` so we can branch to the headless MCP
// stdio bridge before SwiftUI initializes. This is a plain `App`, driven by
// `VerbinalApp.main()` for the normal GUI launch path.
struct VerbinalApp: App {
    @State private var appState = AppState()
    /// The Terms of Use acceptance, one for every window.
    @State private var legal = LegalAgreementService()

    #if os(macOS)
    @State private var frontWindow = FrontWindow()

    init() {
        // Settings opens by the main window, not where it last closed (QA 83, 83-H-4).
        SettingsPlacement.forgetSavedFrame()
        // macOS's window tabs: every main window shows the same screen, and they
        // would take ⌃⇥ and "tab" from the open files (plan 99).
        NSWindow.allowsAutomaticWindowTabbing = false
    }
    #endif

    #if os(iOS)
    init() {
        // Verbinal's notifications show while it is in front too (plan 47 1.4).
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
    }
    #endif

    var body: some Scene {
        #if os(macOS)
        WindowGroup(id: AppWindows.mainID) {
            ContentView(legal: legal)
                .uiWindowPlace(.main)
                .environment(appState)
                .environment(\.locale, appState.locale)
                .mainWindowMinimum()
                // Not over the Terms gate: asked once they are accepted.
                .task(id: legal.hasAcceptedCurrent) {
                    guard legal.hasAcceptedCurrent else { return }
                    NotificationService.requestPermissionIfNeeded()
                }
        }
        .defaultSize(width: 1200, height: 800)
        .commands {
            OpenFilesCommands(appState: appState, frontWindow: frontWindow, isEnabled: legal.hasAcceptedCurrent)

            // File → Export All…
            CommandGroup(after: .saveItem) {
                Divider()
                Button("Export All…") {
                    appState.activeSheet = .export
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(!legal.hasAcceptedCurrent)
            }

            // App → About Verbinal (replaces the auto-generated "About" so
            // we can route to the existing AboutSheet rather than AppKit's
            // stock About panel).
            CommandGroup(replacing: .appInfo) {
                Button("About Verbinal") {
                    appState.activeSheet = .about
                }
                .disabled(!legal.hasAcceptedCurrent)
            }

            // Go menu — mode navigation with ⌘-number shortcuts.
            // Portal + Storage use navigateOrPromptLogin semantics: when
            // signed out, selecting them opens the login sheet with
            // `pendingModeAfterLogin` set so a successful sign-in lands
            // the user on the intended screen.
            CommandMenu("Go") {
                Group {
                    Button("Landing") {
                        appState.navigateBack()
                    }
                    .keyboardShortcut("0", modifiers: .command)

                    Divider()

                    Button("Search") {
                        appState.navigateTo(.search)
                    }
                    .keyboardShortcut("1", modifiers: .command)

                    Button("Research") {
                        appState.navigateTo(.research)
                    }
                    .keyboardShortcut("2", modifiers: .command)

                    Button("FITS Viewer") {
                        appState.navigateTo(.fitsViewer)
                    }
                    .keyboardShortcut("3", modifiers: .command)

                    Button("Cube Viewer") {
                        appState.navigateTo(.cubeViewer)
                    }
                    .keyboardShortcut("4", modifiers: .command)

                    Button("Spec Viewer") {
                        appState.navigateTo(.specViewer)
                    }
                    .keyboardShortcut("9", modifiers: .command)

                    Button("Workflows") {
                        appState.navigateTo(.workflows)
                    }

                    Divider()

                    Button("Portal") {
                        appState.navigateOrPromptLogin(.portal)
                    }
                    .keyboardShortcut("5", modifiers: .command)

                    Button("Storage") {
                        appState.navigateOrPromptLogin(.storage)
                    }
                    .keyboardShortcut("6", modifiers: .command)

                    // Locked like Portal and Storage (plan 69 D6, D7). ⌘8: Go's numbers
                    // are screens, and Image Discovery is a sheet in Portal (plan 84 D3).
                    Button("Remote Analysis") {
                        appState.navigateOrPromptLogin(.remoteAnalysis)
                    }
                    .keyboardShortcut("8", modifiers: .command)

                    Divider()

                    // AI features. The AI Guide route exists independent of the
                    // landing-tile toggle. Image Discovery has no AppMode — it's a
                    // sheet on Portal — so Portal first (openImageDiscovery).
                    Button("AI Guide") {
                        appState.navigateTo(.aiGuide)
                    }
                    .keyboardShortcut("7", modifiers: .command)

                    Button("Image Discovery…") {
                        appState.openImageDiscovery()
                    }
                }
                .disabled(!legal.hasAcceptedCurrent)
            }

            // View menu additions — FITS-viewer zoom, targeting the
            // app-owned tab host so the shortcuts work without a focus
            // dance. ⌘0 belongs to Go ▸ Landing, so Actual Size / Fit
            // take ⌥⌘ variants. Spec Viewer's spectral axis zooms with the
            // same keys (plan 55 tier 1.4). Disabled elsewhere.
            CommandGroup(after: .toolbar) {
                let activeTab = appState.currentMode == .fitsViewer
                    ? appState.fitsTabHost.activeTab : nil
                let spec = appState.currentMode == .specViewer && appState.specViewer.plot != nil
                    ? appState.specViewer : nil

                Divider()

                Button("Zoom In") {
                    if let tab = activeTab { tab.setZoom(tab.viewport.zoom * 1.25) } else { spec?.zoomIn() }
                }
                .keyboardShortcut("+", modifiers: .command)
                .disabled(activeTab == nil && spec == nil)

                Button("Zoom Out") {
                    if let tab = activeTab { tab.setZoom(tab.viewport.zoom / 1.25) } else { spec?.zoomOut() }
                }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(activeTab == nil && spec?.canZoomOut != true)

                Button("Actual Size") {
                    if let tab = activeTab { tab.setZoom(1.0) }
                }
                .keyboardShortcut("1", modifiers: [.command, .option])
                .disabled(activeTab == nil)

                Button("Zoom to Fit") {
                    if let tab = activeTab, tab.lastCanvasSize.width > 0 {
                        tab.fitToWindow(canvasSize: tab.lastCanvasSize)
                    } else {
                        spec?.fit()
                    }
                }
                .keyboardShortcut("0", modifiers: [.command, .option])
                .disabled(activeTab == nil && spec == nil)
            }

            // Help → in-app discovery first, then links to project + issue
            // tracker. macOS users reflexively check Help, so the flagship AI
            // setup and the feature index live at the top.
            CommandGroup(replacing: .help) {
                Group {
                    Button("What Verbinal Can Do…") {
                        appState.activeSheet = .features
                    }
                    Button("Connect an AI Agent…") {
                        appState.activeSheet = .mcpSetupWizard
                    }
                }
                .disabled(!legal.hasAcceptedCurrent)
                Divider()
                Button("Verbinal Help") { NSWorkspace.shared.open(AppLinks.help()) }
                    .keyboardShortcut("?", modifiers: .command)
                Button("Report an Issue") { NSWorkspace.shared.open(AppLinks.newIssue) }
            }
        }

        Settings {
            SettingsView()
                .uiWindowPlace(.settings)
                .opensOnTheMainWindowsDisplay()
                .environment(appState)
                .environment(\.locale, appState.locale)
        }
        #else
        // No notification request at launch: nothing on iOS posts one yet
        // that iOS would show, and the request came over the Terms gate. It
        // is asked when the person turns reminders on (plan 47 1.4).
        WindowGroup {
            ContentView(legal: legal)
                .environment(appState)
                // A FITS file another app sent: the shell opens it in FITS.
                .onOpenURL { url in appState.pendingFITSURL = url }
        }
        #endif
    }
}
