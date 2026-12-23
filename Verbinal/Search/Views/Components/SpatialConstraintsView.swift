// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct SpatialConstraintsView: View {
    @Bindable var formState: SearchFormState
    var resolution: Phase<ResolverResult>
    var onTargetChanged: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Spatial")
                .font(.headline)

            VStack(alignment: .leading, spacing: 4) {
                Text("Target / Coordinates")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    TextField("e.g. M31, 10.68 41.27", text: $formState.target)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel(Text("Target / Coordinates"))
                        .onChange(of: formState.target) { _, _ in
                            onTargetChanged()
                        }
                    resolverStatusIndicator
                }
            }
            .pointableArea("search.target", label: String(localized: "Target / Coordinates"))

            Picker("Resolver", selection: $formState.resolver) {
                ForEach(ResolverValue.allCases) { resolver in
                    Text(resolver.rawValue).tag(resolver)
                }
            }
            .pickerStyle(.menu)
            .onChange(of: formState.resolver) { _, _ in
                onTargetChanged()
            }

            ConstraintField(label: "Radius", value: $formState.searchRadius, hint: "degrees, or 5' or 30 arcsec — 1' when empty")

            ConstraintField(label: "Pixel Scale", value: $formState.pixelScale, hint: "e.g. 0.5..2 arcsec")

            Toggle("Spatial cutout", isOn: $formState.spatialCutout)
                .platformCheckboxToggle()
                .help("Download only the part of each file within the search's circle, cut on CADC's side")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(.background.secondary))
    }

    @ViewBuilder
    private var resolverStatusIndicator: some View {
        switch resolution {
        case .idle:
            EmptyView()
        case .working:
            ProgressView()
                .controlSize(.small)
        case .ready(let result):
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .help("Resolved: RA \(result.coordsRA), Dec \(result.coordsDec)")
                .accessibilityLabel("Resolved: RA \(result.coordsRA), Dec \(result.coordsDec)")
        case .failed(let problem, _):
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(.orange)
                .help(problem.message)
                .accessibilityLabel(Text(problem.message))
        }
    }
}
