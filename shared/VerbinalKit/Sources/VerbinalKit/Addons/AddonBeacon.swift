// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os.log

/// Addon-side runtime. Every addon creates a single `AddonBeacon` in its app
/// entry point (e.g. inside `@main struct VerbinalPiApp`), hands it the static
/// manifest baked into `Contents/Resources/VerbinalAddon.plist`, and observes
/// incoming activation payloads via `activations`.
///
/// The beacon deliberately has no side effects on launch. It is a pure
/// coordinator: holding the manifest in memory for any host-initiated RPC that
/// could come later, and routing URL activations into an `AsyncStream` the
/// addon's SwiftUI root view can drain.
@MainActor
public final class AddonBeacon {

    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "AddonBeacon")

    public let manifest: AddonManifest

    private let continuation: AsyncStream<AddonActivationContext>.Continuation
    public let activations: AsyncStream<AddonActivationContext>

    /// Longest `ctx` read. Any app or web page can send an activation URL.
    private static let longestPayload = 64 * 1024

    public init(manifest: AddonManifest) {
        self.manifest = manifest
        (activations, continuation) = AsyncStream.makeStream(of: AddonActivationContext.self)
        Self.logger.info("AddonBeacon live: \(manifest.addonID, privacy: .public) v\(manifest.version, privacy: .public)")
    }

    /// Call from `AppDelegate.application(_:open:)` or equivalent SwiftUI
    /// `.onOpenURL(_:)` handler. Decodes the `ctx` query parameter and yields
    /// the decoded context onto `activations`.
    ///
    /// A URL with another scheme or host, or a payload that cannot be used,
    /// is logged and dropped — never crashes. One with no `ctx` is a plain
    /// launch.
    public func handleIncomingURL(_ url: URL) {
        // Schemes and hosts are the same in any case (RFC 3986).
        guard url.scheme?.lowercased() == manifest.urlScheme.lowercased() else {
            Self.logger.warning("Ignoring URL with wrong scheme: \(url.scheme ?? "none", privacy: .public) \(url.absoluteString, privacy: .private)")
            return
        }
        guard url.host?.lowercased() == "activate" else {
            Self.logger.warning("Ignoring URL with unsupported host: \(url.host ?? "none", privacy: .public) \(url.absoluteString, privacy: .private)")
            return
        }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        guard let ctxValue = components?.queryItems?.first(where: { $0.name == "ctx" })?.value else {
            // No payload → treat as "launch empty".
            continuation.yield(.launchEmpty)
            return
        }
        guard ctxValue.utf8.count <= Self.longestPayload else {
            Self.logger.warning("Ignoring an activation payload of \(ctxValue.utf8.count) bytes")
            return
        }
        do {
            let context = try AddonActivationContext.decode(from: ctxValue)
            switch context {
            case .openFile(let file) where !file.isFileURL,
                 .openSkyCoordinate(_, _, _, let file?) where !file.isFileURL:
                Self.logger.warning("Ignoring an activation that names no file on this Mac")
            default:
                continuation.yield(context)
            }
        } catch {
            Self.logger.error("Activation decode failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// End-of-process cleanup. SwiftUI apps rarely need to call this —
    /// the stream naturally ends when the app terminates.
    public func finish() {
        continuation.finish()
    }
}
