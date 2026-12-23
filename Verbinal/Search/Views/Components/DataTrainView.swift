// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct DataTrainView: View {
    var dataTrainModel: DataTrainModel
    let formState: SearchFormState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Additional Constraints")
                    .font(.headline)

                if dataTrainModel.isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                }

                Spacer()

                if let date = dataTrainModel.lastRefreshed {
                    Text("Updated \(date, style: .relative) ago")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Button {
                    Task { await dataTrainModel.refreshData() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .disabled(dataTrainModel.isRefreshing)
                .help("Refresh data train from CADC")
                .accessibilityLabel("Refresh data train")
            }

            if dataTrainModel.load.isLoadingFirst {
                HStack {
                    Spacer()
                    ProgressView("Loading data train…")
                    Spacer()
                }
                .frame(height: 120)
            } else if dataTrainModel.load.value == nil, let problem = dataTrainModel.load.problem {
                ProblemView(problem: problem, retry: { Task { await dataTrainModel.refreshData() } })
                    .frame(height: 120)
            } else {
                // A refresh that failed says so above the rows it kept.
                ProblemView(problem: dataTrainModel.load.problem,
                            retry: { Task { await dataTrainModel.refreshData() } }, compact: true)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 8) {
                        let options = dataTrainModel.filteredOptionsByColumn(formState: formState)
                        let ticked = dataTrainModel.currentSelections(formState)
                        ForEach(Array(ADQL.dataTrainColumns.enumerated()), id: \.offset) { index, column in
                            DataTrainColumnView(
                                title: LocalizedStringKey(ADQL.dataTrainColumnLabels[column] ?? column),
                                options: options[index],
                                selection: ticked[index],
                                onToggle: { value in
                                    dataTrainModel.toggleValue(value, at: index, formState: formState)
                                }
                            )
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(.background.secondary))
    }
}
