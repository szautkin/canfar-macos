// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct ResearchRootView: View {
    var researchModel: ResearchModel
    var searchModel: SearchFormModel?

    var body: some View {
        VStack(spacing: 0) {
            if let reason = AppDatabase.shared.openFailure {
                Label("Verbinal could not open its database: what you add to Research and the AI Guide now is lost when you quit. \(reason)",
                      systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.red.opacity(0.08))
                Divider()
            }

            // Error banner
            if let problem = researchModel.downloadProblem {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                    Text(problem.message)
                        .font(.caption)
                    Spacer()
                    Button("Dismiss") { researchModel.dismissDownloadProblem() }
                        .font(.caption)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.red.opacity(0.08))
                Divider()
            }

            // Where a download went, for the moment it is said.
            if let success = researchModel.lastSuccess {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(.green)
                    Text(success)
                        .font(.caption)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.green.opacity(0.08))
                Divider()
            }

            GeometryReader { geometry in
                HStack(spacing: 0) {
                    // Left: the downloads, a quarter of the width and room for a name
                    DownloadedFilesView(model: researchModel, searchModel: searchModel)
                        .frame(width: ResearchPanes.listWidth(geometry.size.width))

                    Divider()

                    // Right: Detail — 3/4 width
                    Group {
                        if let observation = researchModel.selectedObservation {
                            ObservationDetailView(observation: observation, model: researchModel)
                                // Give the detail a per-observation identity so SwiftUI
                                // rebuilds it (and its NoteEditingModel) on selection change
                                // instead of reusing the instance in place. Defense-in-depth
                                // alongside NoteEditingModel's key-safe load/flush.
                                .id(observation.id)
                        } else {
                            emptyState
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .overlay(alignment: .bottom) {
                // Finished and failed rows stay their moment too.
                if !researchModel.activeDownloads.isEmpty {
                    DownloadProgressView(model: researchModel)
                        .frame(maxWidth: .infinity)
                        .background(.bar)
                }
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView(
            "Select an observation",
            systemImage: "tray",
            description: Text("Download observations from Search to view them here.")
        )
    }
}

/// How wide Research's list of downloads is: a quarter of the window, and
/// never less than a record's name needs beside its size and places (QA 84,
/// 84-H-2: a quarter of 720 cut a name to nothing).
enum ResearchPanes {
    static let listMin: CGFloat = 260

    static func listWidth(_ width: CGFloat) -> CGFloat {
        max(listMin, (width * 0.25).rounded())
    }
}
