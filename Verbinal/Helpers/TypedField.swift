// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// A field whose words count once they are whole: when Return is pressed, or the field is left.
///
/// SwiftUI's own field for a number takes it at each key, and may write it back as it is typed: in the
/// FITS Viewer "0.3" was 0 on its way and came out as 3, and a redshift of -0.001 lost its minus (QA 100, V11).
struct TypedField: View {
    let title: LocalizedStringKey
    /// What the field says while nothing is typed.
    let shown: String
    /// Takes the words typed. Those it cannot read it leaves, and the field says `shown` again.
    let take: (String) -> Void
    /// What is being typed; nil when nothing is.
    @State private var typed: String?

    init(_ title: LocalizedStringKey = "", shown: String, take: @escaping (String) -> Void) {
        (self.title, self.shown, self.take) = (title, shown, take)
    }

    var body: some View {
        TextField(title, text: Binding(get: { typed ?? shown }, set: { typed = $0 }),
                  // Told as the field is left, where its focus is told later; a turn on, it can be written again.
                  onEditingChanged: { editing in if !editing { Task { apply() } } })
            .onSubmit(apply)
            // Set elsewhere meanwhile, by a button or a stepper: that is the value.
            .onChange(of: shown) { typed = nil }
            // Gone from the screen with what was typed: it was meant.
            .onDisappear(perform: apply)
    }

    private func apply() {
        guard let words = typed else { return }
        typed = nil
        if words != shown { take(words) }
    }
}
