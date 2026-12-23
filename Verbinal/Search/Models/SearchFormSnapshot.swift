// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A Codable snapshot of all search form fields for persistence.
struct SearchFormSnapshot: Codable, Equatable, Sendable {
    var observationID: String = ""
    var piName: String = ""
    var proposalID: String = ""
    var proposalTitle: String = ""
    var proposalKeywords: String = ""
    var dataRelease: String = ""
    var publicOnly: Bool = false
    var intent: String = ""
    var target: String = ""
    var resolver: String = "ALL"
    /// Optional, so searches saved before it still load.
    var searchRadius: String? = nil
    var pixelScale: String = ""
    var observationDate: String = ""
    var datePreset: String = ""
    var integrationTime: String = ""
    var timeSpan: String = ""
    var spectralCoverage: String = ""
    var spectralSampling: String = ""
    var resolvingPower: String = ""
    var bandpassWidth: String = ""
    var restFrameEnergy: String = ""
    var selectedBands: [String] = []
    var selectedCollections: [String] = []
    var selectedInstruments: [String] = []
    var selectedFilters: [String] = []
    var selectedCalLevels: [String] = []
    var selectedDataTypes: [String] = []
    var selectedObsTypes: [String] = []

    /// Generate a default name for this search snapshot. Uses locale-aware
    /// date formatting + catalog-resolved fallback label so recent-search
    /// chips render in the user's language.
    /// What was looked for first — the target, then the first collection
    /// ("M101 · CFHT"); an M101 search in CFHT was named "CFHT" (QA L3).
    func autoName() -> String {
        let timestamp = SharedFormatters.userMediumDateShortTime.string(from: Date())
        let named = [target.trimmingCharacters(in: .whitespaces), selectedCollections.first ?? ""]
            .filter { !$0.isEmpty }
        guard !named.isEmpty else { return String(localized: "Search \u{2014} \(timestamp)") }
        return "\(named.joined(separator: " \u{00B7} ")) \u{2014} \(timestamp)"
    }

    /// Summary of active filters for display in card. Each fragment goes
    /// through String(localized:) so French users see a translated chip.
    func filterSummary() -> String {
        var parts: [String] = []
        if !target.isEmpty {
            parts.append(String(localized: "Target: \(target)"))
        }
        if !selectedCollections.isEmpty {
            parts.append(String(localized: "Collection: \(selectedCollections.joined(separator: ", "))"))
        }
        if !observationDate.isEmpty {
            parts.append(String(localized: "Date: \(observationDate)"))
        }
        if !observationID.isEmpty {
            parts.append(String(localized: "Obs ID: \(observationID)"))
        }
        if !piName.isEmpty {
            parts.append(String(localized: "PI: \(piName)"))
        }
        if !selectedInstruments.isEmpty {
            parts.append(String(localized: "Instrument: \(selectedInstruments.joined(separator: ", "))"))
        }
        if let asked = IntentValue(rawValue: intent), asked != .any {
            parts.append(String(localized: "Intent: \(asked.displayName)"))
        }
        if publicOnly {
            parts.append(String(localized: "Public only"))
        }
        if let preset = DatePresetValue(rawValue: datePreset), preset != .none {
            parts.append(String(localized: "Date: \(preset.displayName)"))
        }
        // The rest under the names the form gives them.
        let others: [(String, String)] = [
            (String(localized: "Proposal ID"), proposalID),
            (String(localized: "Proposal Title"), proposalTitle),
            (String(localized: "Proposal Keywords"), proposalKeywords),
            (String(localized: "Data Release"), dataRelease),
            (String(localized: "Pixel Scale"), pixelScale),
            (String(localized: "Integration Time"), integrationTime),
            (String(localized: "Time Span"), timeSpan),
            (String(localized: "Spectral Coverage"), spectralCoverage),
            (String(localized: "Spectral Sampling"), spectralSampling),
            (String(localized: "Resolving Power"), resolvingPower),
            (String(localized: "Bandpass Width"), bandpassWidth),
            (String(localized: "Rest-frame Energy"), restFrameEnergy),
            (String(localized: "Band"), selectedBands.joined(separator: ", ")),
            (String(localized: "Filter"), selectedFilters.joined(separator: ", ")),
            (String(localized: "Cal. Level"), selectedCalLevels.joined(separator: ", ")),
            (String(localized: "Data Type"), selectedDataTypes.joined(separator: ", ")),
            (String(localized: "Obs. Type"), selectedObsTypes.joined(separator: ", ")),
        ]
        for (label, value) in others where !value.isEmpty {
            parts.append(String(localized: "\(label): \(value)"))
        }
        if parts.isEmpty {
            return String(localized: "No filters")
        }
        return parts.joined(separator: " | ")
    }
}

// MARK: - SearchFormState ↔ Snapshot Conversion

extension SearchFormState {

    func toSnapshot() -> SearchFormSnapshot {
        SearchFormSnapshot(
            observationID: observationID,
            piName: piName,
            proposalID: proposalID,
            proposalTitle: proposalTitle,
            proposalKeywords: proposalKeywords,
            dataRelease: dataRelease,
            publicOnly: publicOnly,
            intent: intent.rawValue,
            target: target,
            resolver: resolver.rawValue,
            searchRadius: searchRadius.isEmpty ? nil : searchRadius,
            pixelScale: pixelScale,
            observationDate: observationDate,
            datePreset: datePreset.rawValue,
            integrationTime: integrationTime,
            timeSpan: timeSpan,
            spectralCoverage: spectralCoverage,
            spectralSampling: spectralSampling,
            resolvingPower: resolvingPower,
            bandpassWidth: bandpassWidth,
            restFrameEnergy: restFrameEnergy,
            selectedBands: selectedBands,
            selectedCollections: selectedCollections,
            selectedInstruments: selectedInstruments,
            selectedFilters: selectedFilters,
            selectedCalLevels: selectedCalLevels,
            selectedDataTypes: selectedDataTypes,
            selectedObsTypes: selectedObsTypes
        )
    }

    func loadFromSnapshot(_ snapshot: SearchFormSnapshot) {
        observationID = snapshot.observationID
        piName = snapshot.piName
        proposalID = snapshot.proposalID
        proposalTitle = snapshot.proposalTitle
        proposalKeywords = snapshot.proposalKeywords
        dataRelease = snapshot.dataRelease
        publicOnly = snapshot.publicOnly
        intent = IntentValue(rawValue: snapshot.intent) ?? .any
        target = snapshot.target
        resolver = ResolverValue(named: snapshot.resolver) ?? .all
        searchRadius = snapshot.searchRadius ?? ""
        pixelScale = snapshot.pixelScale
        observationDate = snapshot.observationDate
        datePreset = DatePresetValue(rawValue: snapshot.datePreset) ?? .none
        integrationTime = snapshot.integrationTime
        timeSpan = snapshot.timeSpan
        spectralCoverage = snapshot.spectralCoverage
        spectralSampling = snapshot.spectralSampling
        resolvingPower = snapshot.resolvingPower
        bandpassWidth = snapshot.bandpassWidth
        restFrameEnergy = snapshot.restFrameEnergy
        selectedBands = snapshot.selectedBands
        selectedCollections = snapshot.selectedCollections
        selectedInstruments = snapshot.selectedInstruments
        selectedFilters = snapshot.selectedFilters
        selectedCalLevels = snapshot.selectedCalLevels
        selectedDataTypes = snapshot.selectedDataTypes
        selectedObsTypes = snapshot.selectedObsTypes
        // A snapshot keeps no cutout box: another search's tick must not shape its downloads.
        spatialCutout = false
        spectralCutout = false
    }
}
