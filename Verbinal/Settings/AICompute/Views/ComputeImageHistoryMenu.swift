// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import SwiftUI

/// Recent, beside the compute image in Settings ▸ AI Compute: the images
/// sessions have run on, to go back to one (the person, 2026-11-10). The
/// default first, then the others, the newest first, each said with when it
/// was last used and whether the session runs it now. Choosing one makes it
/// the default: the next session starts on it.
struct ComputeImageHistoryMenu: View {
    let listed: [ComputeImageHistory.Listed]
    /// The image the compute session runs now, when one runs.
    let runningNow: String?
    let choose: (String) -> Void

    var body: some View {
        let chosen = listed.first(where: \.isDefault)?.image ?? ""
        Menu {
            // The default checked, as a menu says what is chosen — not greyed,
            // which reads as "unavailable" (seen live, 2026-11-10).
            Picker("Recent", selection: Binding<String>(get: { chosen }, set: { image in
                if image != chosen { choose(image) }
            })) {
                ForEach(listed, id: \.image) { entry in
                    Text(Self.line(entry, runningNow: runningNow)).tag(entry.image)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Label("Recent", systemImage: "clock.arrow.circlepath")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(!listed.contains { !$0.isDefault })
        .help("The compute images used before: choose one to make it the default, for the next session")
        .pointable("settings.aiCompute.recentImages")
    }

    /// One for every row: a formatter is costly to make.
    private static let relativeTime = RelativeDateTimeFormatter()

    /// "verbinal-execution:0.0.2 — default · running now · used 2 hours ago".
    static func line(_ entry: ComputeImageHistory.Listed, runningNow: String?, now: Date = Date()) -> String {
        var said: [String] = []
        if entry.isDefault { said.append(String(localized: "default")) }
        if let runningNow, runningNow == entry.image { said.append(String(localized: "running now")) }
        if let used = entry.lastUsed {
            let when = relativeTime.localizedString(for: used, relativeTo: now)
            said.append(String(localized: "used \(when)"))
        }
        let name = ComputeImageHistory.shortName(entry.image)
        return said.isEmpty ? name : "\(name) — \(said.joined(separator: " · "))"
    }
}
#endif
