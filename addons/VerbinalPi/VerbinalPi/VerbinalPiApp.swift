// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import os.log
import VerbinalKit

private let logger = Logger(subsystem: "com.codebg.Verbinal.addon.notebook", category: "App")

/// Verbinal Pi — Notebook addon app.
///
/// This is a standalone macOS app that ships independently from the Verbinal
/// host on the Mac App Store. It registers itself as a member of the
/// Verbinal app family via:
///   - Bundle ID prefix `com.codebg.Verbinal.addon.notebook`
///   - A manifest baked into `Contents/Resources/VerbinalAddon.plist` that
///     the host reads via `AddonRegistry.discoverInstalled()`.
///   - The `verbinal-notebook://activate?ctx=…` URL scheme the host opens
///     when the user taps the Notebook tile.
///   - The shared Keychain access group `A4ABW5VD88.codebg.verbinal.family`,
///     so the user's CADC token — stored by the host — is readable here
///     without a second login prompt.
@main
struct VerbinalPiApp: App {

    @NSApplicationDelegateAdaptor private var appDelegate: PiAppDelegate
    @State private var tabHost: NotebookTabHostModel
    private let beacon: AddonBeacon

    init() {
        // Load the baked-in manifest from Contents/Resources/VerbinalAddon.plist
        // so host + addon agree on identity. The manifest is the same file
        // `AddonRegistry.discoverInstalled()` reads from this bundle.
        let manifest = Self.loadBakedManifest()

        // Route Keychain through the shared family access group, so the token
        // the host wrote (under kSecAttrService = "com.codebg.Verbinal") is
        // visible to this addon without a second sign-in.
        if case .official(_, let accessGroup) = manifest.trust {
            KeychainStorage.configure(accessGroup: accessGroup)
        }

        self.beacon = AddonBeacon(manifest: manifest)
        _tabHost = State(initialValue: NotebookTabHostModel())
        logger.info("Verbinal Pi launched, manifest v\(manifest.version, privacy: .public)")
    }

    var body: some Scene {
        // One window: the activation stream takes a single reader.
        Window("Verbinal Pi", id: "main") {
            PiRootView(tabHost: tabHost)
                .onOpenURL { url in
                    // A document from Finder, or the host's activation URL.
                    if url.isFileURL {
                        open(url)
                    } else {
                        beacon.handleIncomingURL(url)
                    }
                }
                .task {
                    appDelegate.tabHost = tabHost
                    // Drain activation stream and dispatch to notebook tab host.
                    for await ctx in beacon.activations {
                        await handleActivation(ctx)
                    }
                }
        }
        .windowResizability(.contentSize)
    }

    // MARK: - Activation routing

    @MainActor
    private func handleActivation(_ context: AddonActivationContext) async {
        switch context {
        case .launchEmpty:
            // Nothing to do — welcome screen appears when tabs.isEmpty.
            break

        case .openFile(let url):
            open(url)

        case .openSkyCoordinate(let ra, let dec, _, let fileURL):
            // Future: pre-populate a cone-search / cutout cell. For now,
            // log and open the attached file if present.
            logger.info("Activation with sky coord RA=\(ra) Dec=\(dec); will open \(fileURL?.lastPathComponent ?? "—", privacy: .public)")
            if let fileURL {
                open(fileURL)
            }

        case .custom(let payload):
            logger.info("Custom activation payload: keys=\(payload.keys.joined(separator: ","), privacy: .public)")
        }
    }

    /// Open a file from Finder or an activation payload. The notebook holds the
    /// file's security scope for as long as it is open.
    @MainActor
    private func open(_ url: URL) {
        do {
            try tabHost.openFile(url: url)
        } catch {
            tabHost.lastError = error.localizedDescription
        }
    }

    // MARK: - Manifest loading

    /// The manifest is part of the signed bundle: without it the app is not
    /// the addon the host knows, so a broken build stops here with the reason.
    static func loadBakedManifest(from bundle: Bundle = .main) -> AddonManifest {
        guard let url = bundle.url(forResource: "VerbinalAddon", withExtension: "plist") else {
            fatalError("VerbinalAddon.plist is missing from the app bundle")
        }
        do {
            return try PropertyListDecoder().decode(AddonManifest.self, from: Data(contentsOf: url))
        } catch {
            fatalError("VerbinalAddon.plist could not be read: \(error)")
        }
    }
}

/// Keeps unsaved work and ends the kernels when the app quits.
final class PiAppDelegate: NSObject, NSApplicationDelegate {
    var tabHost: NotebookTabHostModel?

    func applicationWillTerminate(_ notification: Notification) {
        tabHost?.prepareToQuit()
    }
}

// MARK: - Root view

struct PiRootView: View {
    var tabHost: NotebookTabHostModel

    var body: some View {
        NotebookRootView(tabHost: tabHost)
            .frame(minWidth: 800, minHeight: 600)
    }
}
