// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation

/// Watches what the tool list is made from, and says when any of it changed (plan 96 tier 0): the
/// person's permissions, the AI Guide's descriptions and guide tools — whatever `read` reads of
/// observable state. A burst of changes is told once, when it has settled; each connection then
/// looks whether its own list changed.
@MainActor
public final class ToolInputsWatch {
    private let read: @MainActor () -> Void
    private let changed: @MainActor () async -> Void
    private let settle: Duration
    private var watching = true
    private var pending: Task<Void, Never>?

    public init(settle: Duration = .milliseconds(250),
                read: @escaping @MainActor () -> Void,
                changed: @escaping @MainActor () async -> Void) {
        self.read = read
        self.changed = changed
        self.settle = settle
        arm()
    }

    /// Stops watching; a change already seen is not told.
    public func stop() {
        watching = false
        pending?.cancel()
    }

    private func arm() {
        withObservationTracking { read() } onChange: { [weak self] in
            // Called as a value is about to change: it is changed by the time this runs.
            // Detached: the telling is the app's, not of whoever changed the value.
            Task.detached { @MainActor in self?.fired() }
        }
    }

    private func fired() {
        guard watching else { return }
        arm()
        pending?.cancel()
        let settle = settle
        pending = Task { [weak self] in
            try? await Task.sleep(for: settle)
            guard !Task.isCancelled, let self, self.watching else { return }
            // Past settling: the next change starts its own wait and leaves this telling whole.
            self.pending = nil
            await self.changed()
        }
    }
}
