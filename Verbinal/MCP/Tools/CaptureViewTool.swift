// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import ScreenCaptureKit
import VerbinalKit

/// A window as the person sees it.
///
/// Drawing the window's layers ourselves (plan 15 P1) left out what the
/// window server composites — materials, vibrancy and the text on them —
/// so the Portal header and the Cube side panel came out as grey bars and
/// the spectrum's axes blank (plan 19 C1, QA N16). The window server's own
/// picture of Verbinal's window needs no Screen Recording permission: the
/// app's windows are its own, which ScreenCaptureKit's `currentProcess`
/// lists (macOS 14.4). The layers are the fallback, for a window
/// the window server has no picture of.
@MainActor
enum WindowCapture {
    /// Verbinal's frontmost visible window that can be a main window — the
    /// main window, or Settings when it is in front.
    static var frontWindow: NSWindow? {
        NSApp.orderedWindows.first { $0.isVisible && $0.canBecomeMain && $0.contentView != nil }
    }

    /// What the person sees of `window`: its sheet when one is open.
    static func shown(_ window: NSWindow) -> NSWindow {
        window.attachedSheet.map(shown) ?? window
    }

    /// The hint panels over `window`: what the person sees on it — rings,
    /// bubbles, the dimming (plan 30 C).
    static func hintPanels(over window: NSWindow) -> [NSWindow] {
        (window.childWindows ?? []).filter {
            $0.isVisible && PointableID.Window(identifier: $0.identifier?.rawValue) == .hints
        }
    }

    /// What lies over `window` as the person sees it, to draw over its
    /// picture: its sheets, where the window server keeps them as windows of
    /// their own, and the hints over it and over each sheet.
    static func over(_ window: NSWindow) -> (sheets: [NSWindow], hints: [NSWindow]) {
        var sheets: [NSWindow] = []
        var top = window
        while let sheet = top.attachedSheet { sheets.append(sheet); top = sheet }
        return (sheetsAreOwnWindows ? sheets : [], ([window] + sheets).flatMap(hintPanels(over:)))
    }

    /// Whether a sheet is a window of its own in the window server's
    /// pictures. Seen on macOS 27, it is not: a window's picture holds its
    /// sheet, and the sheet's own is empty (a confirmation) or a small copy
    /// of the whole window (a SwiftUI sheet) — laid over it, a window inside
    /// the window (2026-11-14). Taken to be so from macOS 26, whose sheets
    /// first sat inside their window; before it, a sheet is drawn over.
    static var sheetsAreOwnWindows: Bool {
        if #available(macOS 26, *) { false } else { true }
    }

    /// What the person sees of a window: the picture, the window it is of,
    /// whether the window server drew it, and whether hints are in it.
    struct Seen {
        let image: CGImage
        let window: NSWindow
        let byScreen: Bool
        let hints: Bool
    }

    /// `front` as the person sees it — its sheet and the hints over it — as
    /// the window server composites it; with no picture from it, the layers
    /// of what is in front, its sheet when one is open. A sheet alone was
    /// pictured empty: the window server draws it into its window (macOS 27;
    /// live, 2026-11-14, Delete the Project? came out white).
    static func seen(_ front: NSWindow, maxSide: Int) async -> Seen? {
        if let screen = await composite(front, maxSide: maxSide) {
            return Seen(image: screen.image, window: front, byScreen: true, hints: screen.hints)
        }
        let shown = shown(front)
        guard let view = shown.contentView, let image = image(of: view, maxSide: maxSide) else { return nil }
        return Seen(image: image, window: shown, byScreen: false, hints: false)
    }

    /// `window` as the window server composites it, with what lies over it —
    /// a sheet the window server keeps as a window of its own, the hints —
    /// drawn where it lies, its longer side at most `maxSide` pixels; nil
    /// when it has no picture of it (off screen).
    static func composited(_ window: NSWindow, maxSide: Int) async -> CGImage? {
        await composite(window, maxSide: maxSide)?.image
    }

    /// `composited`, and whether a hint panel is in the picture.
    private static func composite(_ window: NSWindow, maxSide: Int) async -> (image: CGImage, hints: Bool)? {
        guard window.isVisible else { return nil }
        let lying = over(window), server = windowServer
        let above = lying.sheets + lying.hints
        // Where each lay as it was asked for: a window may move while the server answers.
        let frame = window.frame, frames = above.map(\.frame)
        guard let taken = await answered(within: patience, { Pictures(await server([window] + above)) })?.images,
              let image = taken.first ?? nil else { return nil }
        let pictures = Array(taken.dropFirst())
        let hints = pictures.dropFirst(lying.sheets.count).contains { $0 != nil }
        let panels = zip(frames, pictures).compactMap { where_, picture in
            picture.map { (frame: where_, image: $0) }
        }
        let drawn = await draw(Pictures([image]), over: frame,
                               panels: panels.map(\.frame), Pictures(panels.map(\.image)), maxSide: maxSide)
        return drawn?.images.first.flatMap { $0 }.map { (image: $0, hints: hints) }
    }

    /// The window's picture with each panel's where it lies, scaled to
    /// `maxSide`: megapixels, so off the main actor.
    nonisolated private static func draw(_ picture: Pictures, over window: CGRect,
                                         panels frames: [CGRect], _ pictures: Pictures, maxSide: Int) async -> Pictures? {
        guard let image = picture.images.first ?? nil else { return nil }
        let scale = min(1, CGFloat(maxSide) / CGFloat(max(image.width, image.height)))
        guard scale < 1 || !frames.isEmpty else { return picture }
        let width = max(1, Int((CGFloat(image.width) * scale).rounded())), height = max(1, Int((CGFloat(image.height) * scale).rounded()))
        guard window.width > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        // Each where it lies over the window: screen points, bottom-up as the context is.
        let perPoint = CGFloat(width) / window.width
        for (frame, panel) in zip(frames, pictures.images) {
            guard let panel else { continue }
            context.draw(panel, in: CGRect(x: (frame.minX - window.minX) * perPoint, y: (frame.minY - window.minY) * perPoint,
                                           width: frame.width * perPoint, height: frame.height * perPoint))
        }
        return context.makeImage().map { Pictures([$0]) }
    }

    /// How long the window server is waited for. With the screen locked it
    /// never answered — the suite waited 5½ hours, 2026-11-14 — and
    /// `capture_view` would have: after this, the layers are drawn instead.
    static var patience: Duration = .seconds(10)

    /// The window server's pictures of `windows`, in order, nil for one it
    /// has none of; the tests stand in for it.
    static var windowServer: @MainActor ([NSWindow]) async -> [CGImage?] = { await pictures(of: $0) }

    private static func pictures(of windows: [NSWindow]) async -> [CGImage?] {
        guard let own = try? await SCShareableContent.currentProcess else { return windows.map { _ in nil } }
        // All asked at once, so they share the wait and show one moment; answered in order.
        let asked = windows.map { window in Task { Pictures([await picture(of: window, among: own.windows)]) } }
        var taken: [CGImage?] = []
        for one in asked { taken += await one.value.images }
        return taken
    }

    /// `work`'s answer, or nil when it has none within `limit`: work that
    /// never answers, and does not stop when given up on, is left, not waited for.
    static func answered<T: Sendable>(within limit: Duration, _ work: @escaping @MainActor () async -> T) async -> T? {
        let gate = AnswerGate<T>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                gate.continuation = continuation
                gate.working = Task { @MainActor in gate.open(await work()) }
                gate.timer = Task { @MainActor in
                    try? await Task.sleep(for: limit)
                    guard !Task.isCancelled else { return }
                    gate.open(nil)
                }
            }
        } onCancel: {
            // Runs on the main actor after the continuation is set, as this call holds it until then.
            Task { @MainActor in gate.open(nil) }
        }
    }

    /// The window server's picture of one window — without its shadow, at
    /// the screen's full resolution — from Verbinal's own `windows`; nil when
    /// it has none (off screen).
    private static func picture(of window: NSWindow, among windows: [SCWindow]) async -> CGImage? {
        guard window.isVisible, window.windowNumber > 0,
              let shared = windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { return nil }
        let filter = SCContentFilter(desktopIndependentWindow: shared)
        let configuration = SCStreamConfiguration()
        configuration.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
        configuration.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
        configuration.ignoreShadowsSingleWindow = true
        configuration.showsCursor = false
        configuration.captureResolution = .best
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration),
              image.width > 1, image.height > 1 else { return nil }
        return image
    }

    /// `view` drawn upright from its layers, its longer side at most `maxSide` pixels.
    static func image(of view: NSView, maxSide: Int) -> CGImage? {
        let size = view.bounds.size
        guard size.width >= 1, size.height >= 1, let layer = view.layer else { return nil }
        let backing = view.window?.backingScaleFactor ?? 2
        let scale = min(backing, CGFloat(maxSide) / max(size.width, size.height))
        let width = max(1, Int((size.width * scale).rounded())), height = max(1, Int((size.height * scale).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // A layer tree renders top-down into a bottom-up bitmap: turn it over.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        layer.render(in: context)
        return context.makeImage()
    }
}

/// The window server's pictures, handed from its task: a picture is never changed once taken.
private struct Pictures: @unchecked Sendable {
    let images: [CGImage?]
    init(_ images: [CGImage?]) { self.images = images }
}

/// One answer for `WindowCapture.answered`: the work's, or none when its time is up — whichever comes first.
@MainActor
private final class AnswerGate<T: Sendable> {
    var continuation: CheckedContinuation<T?, Never>?
    var working: Task<Void, Never>?
    var timer: Task<Void, Never>?

    func open(_ answer: T?) {
        guard let continuation else { return }
        self.continuation = nil
        timer?.cancel()
        working?.cancel()
        (timer, working) = (nil, nil)
        continuation.resume(returning: answer)
    }
}

extension ViewerImageTool {
    /// `capture_view` — the shape the viewers' pictures take, for the window.
    static func window(picture: @escaping @Sendable (Int) async throws -> ViewerPicture) -> Self {
        Self(definition: AIToolDefinition.withStaticSchema(
            name: "capture_view",
            description: "See Verbinal's window as the person sees it — whatever screen, sheet or Settings section is in front — as a picture, with a caption naming the window, its size and the mode. For checking what the app shows (a layout, a message, a state) rather than asking. The picture is the window as composited on screen (`drawnBy: \"screen\"`), with the hints shown over it (`hints: true`) — rings, bubbles and the dimming, as the person sees them; for a window not on screen it is drawn from its layers (`drawnBy: \"layers\"`), where a material's text can be missing and a Metal-drawn view blank — get_fits_image and get_cube_image draw the viewers' images. Capped to stay under the client's response limit.",
            schema: ViewerImageArgs.schema), picture: picture)
    }
}
