// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// Things to know, each with what can be done about it (plan 59 M2, M3): the
/// cautions above Run, and a result's warnings. A remedy is a button that
/// applies it; a note that only informs has none. One block, so a caution
/// and a warning look and act alike.
struct AnalysisNotesBlock: View {
    struct Note: Identifiable {
        let id: String
        let text: String
        let remedies: [AnalysisRemedy]
    }

    let notes: [Note]
    let analysis: String
    /// Where its hints point: `<place>.<n>.<remedy code>`.
    let place: String
    let apply: (AnalysisRemedy) -> Void

    var body: some View {
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(notes.enumerated()), id: \.element.id) { index, note in
                    VStack(alignment: .leading, spacing: 6) {
                        Label(note.text, systemImage: "exclamationmark.triangle")
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .symbolRenderingMode(.multicolor)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                        if !note.remedies.isEmpty {
                            FlowLayout(spacing: 6) {
                                ForEach(note.remedies, id: \.code) { remedy in
                                    Button(Analyses.said(remedy, analysis: analysis)) { apply(remedy) }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .help(remedy.run ? String(localized: "Changes it and runs again") : String(localized: "Changes it in the form"))
                                        .pointable("\(place).\(index).\(remedy.code)")
                                }
                            }
                            .padding(.leading, 22)
                        }
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityElement(children: .contain)
        }
    }
}

extension Analyses {
    /// A kit sentence in the person's language: its template looked up in the
    /// app's strings, filled with its values (a test holds each to its French).
    static func said(_ saying: AnalysisSaying) -> String {
        AnalysisSaying.fill(Bundle.main.localizedString(forKey: saying.template, value: saying.template, table: nil), saying.values)
    }

    /// A caution, as the person reads it; its English when this build cannot word it.
    static func said(_ caution: AnalysisCaution, analysis: String) -> String {
        caution.saying(analysis: analysis).map(said) ?? caution.text
    }

    /// A remedy's button, as the person reads it.
    static func said(_ remedy: AnalysisRemedy, analysis: String) -> String {
        remedy.saying(analysis: analysis).map(said) ?? remedy.text
    }
}
