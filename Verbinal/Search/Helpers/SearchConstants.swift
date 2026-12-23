// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os
import VerbinalKit

// MARK: - TAP Configuration

/// CADC archive endpoints used by the Search module.
///
/// **DRY policy**: the canonical home for these URLs is
/// ``APIEndpoints`` in `VerbinalKit`. This enum only forwards to the
/// configured instance so Search/ call sites needn't carry one around;
/// it must never spell a path itself. New callers in other modules
/// should depend on `APIEndpoints` directly.
enum TAPConfig {
    /// Shared instance — single source of truth for archive URLs. Configured
    /// once at launch from the effective endpoint settings (`AppState.init`,
    /// which runs before any view model exists), so an overridden or
    /// registry-resolved `archiveBaseURL` redirects every TAP/resolver/
    /// DataLink/pkg call. The CANFAR default covers tests and previews that
    /// never call `configure`.
    /// Behind a lock: searches read it off the main actor.
    private static let configured = OSAllocatedUnfairLock<any EndpointsSource>(initialState: APIEndpoints())
    static var source: any EndpointsSource { configured.withLock { $0 } }
    /// The archive's endpoints now: the app's live ones once configured,
    /// so a registry answer reaches Search and Research (plan 53 A2).
    static var endpoints: APIEndpoints { source.current }

    /// Call once at app launch, before any Search/Research model is built.
    static func configure(_ source: any EndpointsSource) {
        configured.withLock { $0 = source }
    }

    static var syncURL: String { endpoints.tapSyncURL }
    static var resolverURL: String { endpoints.targetResolverURL }
    static var datalinkURL: String { endpoints.datalinkURL }
    static var downloadURL: String { endpoints.caom2PkgURL }
    static var metaURL: String { endpoints.caom2MetaURL }
    static var maxRecords: Int { endpoints.tapMaxRecords }
    static let format = "csv"
}

enum CADCExternalURLs {
    static var caom2uiView: String { TAPConfig.endpoints.caom2UIViewURL }
}

// MARK: - ADQL text

/// Escape single quotes for ADQL string literals: every typed value written
/// between quotes goes through this.
func escapeSql(_ str: String) -> String {
    str.replacingOccurrences(of: "'", with: "''")
}

// MARK: - ADQL Constants

enum ADQL {

    static let selectColumns: [String] = [
        "isDownloadable(Plane.publisherID) AS \"Download\"",
        "Observation.observationURI AS \"Preview\"",
        "Plane.publisherID AS \"Publisher ID\"",
        "Observation.collection AS \"Collection\"",
        "Observation.sequenceNumber AS \"Sequence Number\"",
        "Plane.productID AS \"Product ID\"",
        "COORD1(CENTROID(Plane.position_bounds)) AS \"RA (J2000.0)\"",
        "COORD2(CENTROID(Plane.position_bounds)) AS \"Dec. (J2000.0)\"",
        "Observation.target_name AS \"Target Name\"",
        "Plane.time_bounds_lower AS \"Start Date\"",
        "Plane.time_exposure AS \"Int. Time\"",
        "Observation.instrument_name AS \"Instrument\"",
        "Plane.energy_bandpassName AS \"Filter\"",
        "Plane.calibrationLevel AS \"Cal. Lev.\"",
        "Observation.type AS \"Obs. Type\"",
        "Observation.proposal_id AS \"Proposal ID\"",
        "Observation.proposal_pi AS \"P.I. Name\"",
        "Plane.dataRelease AS \"Data Release\"",
        "Observation.observationID AS \"Obs. ID\"",
        "Plane.energy_bounds_lower AS \"Min. Wavelength\"",
        "Plane.energy_bounds_upper AS \"Max. Wavelength\"",
        "AREA(Plane.position_bounds) AS \"Field of View\"",
        "Plane.position_bounds AS \"Shape\"",
        "Plane.position_sampleSize AS \"Pixel Scale\"",
        "Plane.energy_resolvingPower AS \"Resolving Power\"",
        "Plane.time_bounds_upper AS \"End Date\"",
        "Plane.dataProductType AS \"Data Type\"",
        "Observation.target_moving AS \"Moving Target\"",
        "Plane.provenance_name AS \"Provenance Name\"",
        "Observation.intent AS \"Intent\"",
        "Observation.target_type AS \"Target Type\"",
        "Observation.target_standard AS \"Target Standard\"",
        "Observation.target_keywords AS \"Target Keywords\"",
        "Observation.algorithm_name AS \"Algorithm Name\"",
        "Observation.proposal_title AS \"Proposal Title\"",
        "Observation.proposal_keywords AS \"Proposal Keywords\"",
        "Plane.position_resolution AS \"IQ\"",
        "Observation.instrument_keywords AS \"Instrument Keywords\"",
        "Plane.energy_transition_species AS \"Molecule\"",
        "Plane.energy_transition_transition AS \"Transition\"",
        "Observation.proposal_project AS \"Proposal Project\"",
        "Plane.energy_emBand AS \"Band\"",
        "Plane.provenance_version AS \"Prov. Version\"",
        "Plane.provenance_project AS \"Prov. Project\"",
        "Plane.provenance_runID AS \"Prov. Run ID\"",
        "Plane.provenance_lastExecuted AS \"Prov. Last Executed\"",
        "Plane.energy_restwav AS \"Rest-frame Energy\"",
        "Observation.requirements_flag AS \"Quality\"",
    ]

    static let fromClause = "caom2.Plane AS Plane JOIN caom2.Observation AS Observation ON Plane.obsID = Observation.obsID"

    static let qualityFilter = "( Plane.quality_flag IS NULL OR Plane.quality_flag != 'junk' )"

    /// The observation's text fields, in the order the query writes them: a
    /// field that matches part of its value, or the whole (with `*`).
    static let observationTextFields: [(utype: String, column: String, matchesPart: Bool)] = [
        ("Observation.observationID", "Observation.observationID", false),
        ("Observation.proposal.pi", "Observation.proposal_pi", true),
        ("Observation.proposal.id", "Observation.proposal_id", true),
        ("Observation.proposal.title", "Observation.proposal_title", true),
        ("Observation.proposal.keywords", "Observation.proposal_keywords", true),
    ]

    static let observationTAPColumns = Dictionary(uniqueKeysWithValues: observationTextFields.map { ($0.utype, $0.column) })
    static let wildTextFields = Set(observationTextFields.filter(\.matchesPart).map(\.utype))
    static let exactTextFields = Set(observationTextFields.filter { !$0.matchesPart }.map(\.utype))

    static let defaultSearchRadius = 1.0 / 60.0

    /// The widest cone CADC searches, degrees: "radius must not be greater
    /// than 90 degrees or less than 0", answered as HTTP 500 and asked again
    /// three times (plan 74 S-B3). A radius is above 0 and at most this.
    static let maxSearchRadius = 90.0

    /// Whether `degrees` is a cone CADC searches.
    static func isSearchRadius(_ degrees: Double) -> Bool {
        degrees.isFinite && degrees > 0 && degrees <= maxSearchRadius
    }

    static let pixelScaleFactors: [String: Double] = [
        "arcsec": 1,
        "arcmin": 60,
        "deg": 3600,
    ]

    /// The data train's columns, in its order.
    private static let dataTrainFields: [(utype: String, column: String, label: String)] = [
        ("Plane.energy.emBand", "Plane.energy_emBand", "Band"),
        ("Observation.collection", "Observation.collection", "Collection"),
        ("Observation.instrument.name", "Observation.instrument_name", "Instrument"),
        ("Plane.energy.bandpassName", "Plane.energy_bandpassName", "Filter"),
        ("Plane.calibrationLevel", "Plane.calibrationLevel", "Cal. Level"),
        ("Plane.dataProductType", "Plane.dataProductType", "Data Type"),
        ("Observation.type", "Observation.type", "Obs. Type"),
    ]

    static let dataTrainColumns = dataTrainFields.map(\.utype)
    static let dataTrainObservationColumns = Dictionary(uniqueKeysWithValues: dataTrainFields.map { ($0.utype, $0.column) })
    static let dataTrainColumnLabels = Dictionary(uniqueKeysWithValues: dataTrainFields.map { ($0.utype, $0.label) })
}

// MARK: - Spatial TAP Column Mappings

enum SpatialTAPColumns {
    static let targetName = "Observation.target_name"
    static let positionBounds = "Plane.position_bounds"
    static let sampleSize = "Plane.position_sampleSize"
}

// MARK: - Spectral TAP Column Mappings

enum SpectralTAPColumns {
    static let boundsLower = "Plane.energy_bounds_lower"
    static let boundsUpper = "Plane.energy_bounds_upper"
    static let sampleSize = "Plane.energy_sampleSize"
    static let boundsWidth = "Plane.energy_bounds_width"
    static let restwav = "Plane.energy_restwav"
    static let resolvingPower = "Plane.energy_resolvingPower"
}

// MARK: - Temporal TAP Column Mappings

enum TemporalTAPColumns {
    static let timeBoundsSamples = "Plane.time_bounds_samples"
    static let timeExposure = "Plane.time_exposure"
    static let timeBoundsWidth = "Plane.time_bounds_width"
}
