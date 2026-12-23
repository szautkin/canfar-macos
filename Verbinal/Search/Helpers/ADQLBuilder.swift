// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Top-level ADQL query builder orchestrator.
/// Calls all domain builders and assembles the full ADQL query.
enum ADQLBuilder {

    /// Build a complete ADQL query from the search form state.
    static func buildQuery(
        formState: SearchFormState,
        resolverCoords: (ra: String, dec: String)?
    ) -> String {
        var allClauses: [String] = []

        // Observation text constraints
        let observationValues: [String: String] = [
            "Observation.observationID": formState.observationID,
            "Observation.proposal.pi": formState.piName,
            "Observation.proposal.id": formState.proposalID,
            "Observation.proposal.title": formState.proposalTitle,
            "Observation.proposal.keywords": formState.proposalKeywords,
        ]
        allClauses += ObservationBuilder.buildWhere(values: observationValues)

        // Spatial constraints
        allClauses += SpatialBuilder.buildWhere(SpatialBuilder.Params(
            target: formState.target,
            resolver: formState.resolver,
            resolverCoords: resolverCoords,
            pixelScale: formState.pixelScale,
            searchRadius: formState.searchRadius
        ))

        // Temporal constraints
        allClauses += TemporalBuilder.buildWhere(
            date: formState.observationDate,
            preset: formState.datePreset,
            exposure: formState.integrationTime,
            timeSpan: formState.timeSpan
        )

        // Spectral constraints
        allClauses += SpectralBuilder.buildWhere(
            coverage: formState.spectralCoverage,
            sampling: formState.spectralSampling,
            resolvingPower: formState.resolvingPower,
            bandpassWidth: formState.bandpassWidth,
            restFrameEnergy: formState.restFrameEnergy
        )

        // Data train constraints
        let dataTrainSelections: [String: [String]] = [
            "Plane.energy.emBand": formState.selectedBands,
            "Observation.collection": formState.selectedCollections,
            "Observation.instrument.name": formState.selectedInstruments,
            "Plane.energy.bandpassName": formState.selectedFilters,
            "Plane.calibrationLevel": formState.selectedCalLevels,
            "Plane.dataProductType": formState.selectedDataTypes,
            "Observation.type": formState.selectedObsTypes,
        ]
        allClauses += DataTrainBuilder.buildWhere(selections: dataTrainSelections)

        // Intent
        if let intentClause = MiscBuilder.buildIntentClause(formState.intent) {
            allClauses.append(intentClause)
        }

        // Public only
        if let publicClause = MiscBuilder.buildPublicOnlyClause(formState.publicOnly) {
            allClauses.append(publicClause)
        }

        // Data release date
        if let releaseClause = MiscBuilder.buildDataReleaseClause(formState.dataRelease) {
            allClauses.append(releaseClause)
        }

        // Always add quality filter
        allClauses.append(ADQL.qualityFilter)

        // Assemble
        let select = "SELECT " + ADQL.selectColumns.joined(separator: ",\n       ")
        let from = "FROM " + ADQL.fromClause
        let whereClause = allClauses.joined(separator: "\nAND ")

        return "\(select)\n\(from)\nWHERE \(whereClause)"
    }

    /// The first number typed that the query has no clause for, with its
    /// field's name as the form writes it. Such an entry would be left out
    /// unsaid, and the search would be wider than asked.
    static func unreadEntry(in form: SearchFormState) -> (field: String, text: String)? {
        func spectral(coverage: String = "", sampling: String = "", power: String = "",
                      width: String = "", rest: String = "") -> [String] {
            SpectralBuilder.buildWhere(coverage: coverage, sampling: sampling, resolvingPower: power,
                                       bandpassWidth: width, restFrameEnergy: rest)
        }
        func temporal(exposure: String = "", span: String = "") -> [String] {
            TemporalBuilder.buildWhere(date: "", preset: .none, exposure: exposure, timeSpan: span)
        }
        let entries: [(field: String, text: String, clauses: (String) -> [String])] = [
            (String(localized: "Pixel Scale"), form.pixelScale, { [SpatialBuilder.buildPixelScaleClause($0)].compactMap { $0 } }),
            (String(localized: "Integration Time"), form.integrationTime, { temporal(exposure: $0) }),
            (String(localized: "Time Span"), form.timeSpan, { temporal(span: $0) }),
            (String(localized: "Spectral Coverage"), form.spectralCoverage, { spectral(coverage: $0) }),
            (String(localized: "Spectral Sampling"), form.spectralSampling, { spectral(sampling: $0) }),
            (String(localized: "Resolving Power"), form.resolvingPower, { spectral(power: $0) }),
            (String(localized: "Bandpass Width"), form.bandpassWidth, { spectral(width: $0) }),
            (String(localized: "Rest-frame Energy"), form.restFrameEnergy, { spectral(rest: $0) }),
        ]
        for entry in entries {
            let text = entry.text.trimmingCharacters(in: .whitespaces)
            if !text.isEmpty, entry.clauses(text).isEmpty { return (entry.field, text) }
        }
        return nil
    }
}
