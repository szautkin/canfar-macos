// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import VerbinalKit

/// Orchestrates the search form: form state, target resolution, query building, search execution,
/// and persistence (recent searches, saved queries).
@Observable
@MainActor
final class SearchFormModel {
    let formState = SearchFormState()
    let resultsModel = SearchResultsModel()
    let dataTrainModel: DataTrainModel
    let recentSearchStore: RecentSearchStore
    let savedQueryStore: SavedQueryStore

    let tapClient: TAPClient
    /// The archive's TAP_SCHEMA, shared by the ADQL editor's checker and
    /// the agent tools.
    let tapSchema: TapSchemaService
    private let resolverService: TargetResolverService

    // Target resolution state
    /// The target's position (plan 38): resolving, resolved, or why not.
    var resolution: Phase<ResolverResult> = .idle
    /// What the resolver found for the target as it is now; nil while it
    /// resolves, and when it found nothing.
    var resolverResult: ResolverResult? { if case .ready(let result) = resolution { result } else { nil } }

    // Search execution state (plan 38)
    /// The search: running (since when), done (its row count), or why not —
    /// a refused query too. A cancelled one leaves what was there.
    private(set) var query: Phase<Int> = .idle
    var isSearching: Bool { query.isWorking }
    /// When the running search began — the screen says how long it has waited.
    var searchStartedAt: Date? { query.attempt?.started }
    var searchError: String? { query.problem?.message }

    /// How a search ended. Agent tools report it: a search the person
    /// cancelled is neither a result nor an error, and one the checker
    /// refused was never sent (QA L13).
    enum SearchOutcome: Equatable, Sendable {
        case completed(rows: Int)
        case failed(String)
        case cancelled
        case refused(String)
    }

    /// Whether the results table holds what was last asked for — the one
    /// signal the screen and the tools read (plan 36 2.12; QA P4-2: a read
    /// right after a search started took the grid as "no results").
    enum Readiness: String, Sendable {
        /// A search runs; the rows are the previous search's, or none.
        case searching
        /// The last search failed (`searchError`); the rows are an earlier one's.
        case failed
        case ready
        /// No search has filled the table.
        case empty
    }

    var readiness: Readiness {
        if isSearching { return .searching }
        if searchError != nil { return .failed }
        return resultsModel.results.isEmpty ? .empty : .ready
    }

    /// The query in flight; `cancelSearch()` stops it.
    private var runningQuery: Task<(headers: [String], rows: [[String]]), Error>?

    // Tab state
    enum SearchTab: String, CaseIterable, Identifiable {
        case search, results, adql
        var id: String { rawValue }
    }
    var selectedTab: SearchTab = .search

    // Debounce task for target resolution
    private var resolveTask: Task<Void, Never>?

    // Stores are constructed inside the @MainActor init body so the
    // strict-concurrency check doesn't reject parameter defaults
    // evaluated in the caller's isolation context (the SwiftUI
    // @State property-wrapper init position isn't always inferred
    // MainActor at the syntactic call site).
    /// Where a search's end is told, for assistants (plan 96 tier 4), and how many have ended.
    private let happenings: Observers<AppHappening>
    @ObservationIgnored private var searches = 0

    init(tapClient: TAPClient = TAPClient(),
         recentSearchStore: RecentSearchStore? = nil,
         savedQueryStore: SavedQueryStore? = nil,
         happenings: Observers<AppHappening> = AppHappenings.shared) {
        self.happenings = happenings
        self.tapClient = tapClient
        self.tapSchema = TapSchemaService(tapClient: tapClient)
        self.recentSearchStore = recentSearchStore ?? RecentSearchStore()
        self.savedQueryStore = savedQueryStore ?? SavedQueryStore()
        self.resolverService = TargetResolverService(tapClient: tapClient)
        self.dataTrainModel = DataTrainModel(
            dataTrainService: DataTrainService(tapClient: tapClient)
        )
    }

    // MARK: - Coordinate Pre-population

    /// Pre-populate the search form with sky coordinates (decimal degrees) from an
    /// external source such as the FITS viewer crosshair. Sets `resolver = .none`
    /// since we already have resolved coordinates — no name lookup needed.
    func setSearchCoordinates(ra: Double, dec: Double) {
        formState.target = String(format: "%.6f %.6f", ra, dec)
        formState.resolver = .none
        resolution = .idle
        resolveTask?.cancel()
        selectedTab = .search
    }

    // MARK: - Target Resolution

    func targetChanged() {
        resolveTask?.cancel()

        let target = formState.target.trimmingCharacters(in: .whitespaces)
        guard !target.isEmpty, formState.resolver != .none, !SpatialBuilder.isPosition(target) else {
            resolution = .idle
            return
        }

        // Resolving from the keystroke; the lookup waits for a pause.
        let attempt = resolution.begin()
        resolveTask = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            await resolve(target, attempt)
        }
    }

    /// Resolve the current target immediately (no debounce) and wait for
    /// the outcome. The `set_search_form` agent tool uses this so an
    /// immediate `execute` sees resolver coordinates the same way a user
    /// who paused after typing would.
    func resolveTargetNow() async {
        resolveTask?.cancel()
        let target = formState.target.trimmingCharacters(in: .whitespaces)
        // A position is searched as written: no name to ask about.
        guard !target.isEmpty, formState.resolver != .none, !SpatialBuilder.isPosition(target) else {
            resolution = .idle
            return
        }
        await resolve(target, resolution.begin())
    }

    /// The one way a target is resolved: a position, or why not — a newer
    /// lookup's answer is the one kept.
    private func resolve(_ target: String, _ attempt: Attempt) async {
        do {
            // The name alone: "M101 0.2deg" asks about M101.
            let name = SpatialBuilder.nameAndRadius(target).name
            let result = try await resolverService.resolve(target: name, service: formState.resolver)
            guard !result.coordsRA.isEmpty, !result.coordsDec.isEmpty else {
                throw Problem(.notFound, String(localized: "No coordinates found"), retry: false)
            }
            resolution.finish(attempt, with: .success(result))
        } catch {
            resolution.finish(attempt, with: .failure(error))
        }
    }

    // MARK: - Search (from form)

    /// The resolved target's position, when the resolver found one.
    var resolverCoords: (ra: String, dec: String)? {
        guard let result = resolverResult, !result.coordsRA.isEmpty, !result.coordsDec.isEmpty else { return nil }
        return (ra: result.coordsRA, dec: result.coordsDec)
    }

    /// The search's cutout boxes, with what they cut to.
    var searchCutout: SearchCutout {
        SearchCutout(hints: cutoutHints, spatial: formState.spatialCutout, spectral: formState.spectralCutout)
    }

    /// What the search asks for that a cutout of one of its results can
    /// start from: its circle and its wavelengths, read by the builders
    /// that write the query.
    var cutoutHints: CutoutHints? {
        let circle = SpatialBuilder.circle(SpatialBuilder.Params(
            target: formState.target, resolver: formState.resolver,
            resolverCoords: resolverCoords, pixelScale: formState.pixelScale,
            searchRadius: formState.searchRadius))
        let band = SpectralBuilder.coverageInterval(formState.spectralCoverage)
        guard circle != nil || band != nil else { return nil }
        return CutoutHints(ra: circle?.ra, dec: circle?.dec, radius: circle?.radius, bandMin: band?.min, bandMax: band?.max)
    }

    @discardableResult
    func executeSearch(attribution: AgentAttribution? = nil) async -> SearchOutcome {
        told(await searchForm(attribution), from: .form)
    }

    /// A search's end, told; the outcome as it was.
    private func told(_ outcome: SearchOutcome, from tab: AppHappening.SearchTab) -> SearchOutcome {
        searches += 1
        let end: AppHappening.SearchEnd, rows: Int?
        switch outcome {
        case .completed(let count): (end, rows) = (.completed, count)
        case .failed: (end, rows) = (.failed, nil)
        case .cancelled: (end, rows) = (.cancelled, nil)
        case .refused: (end, rows) = (.refused, nil)
        }
        happenings.notify(.searchFinished(search: searches, tab: tab, outcome: end, rows: rows))
        return outcome
    }

    /// Why what is typed cannot be searched as written; nil when it can.
    private var entryProblem: String? {
        if let date = TemporalBuilder.dateProblem(formState.observationDate)
            ?? TemporalBuilder.dateProblem(formState.dataRelease) { return date.said }
        guard let entry = ADQLBuilder.unreadEntry(in: formState) else { return nil }
        return String(localized: "\(entry.field): “\(entry.text)” cannot be searched. Write a number, a range as 1..2 or a bound as > 1, with a unit where the field takes one")
    }

    private func searchForm(_ attribution: AgentAttribution?) async -> SearchOutcome {
        // A date not searched as typed is said, not dropped or rolled over (QA 79, 79-S-2);
        // nor is a number left out of the query.
        if let said = entryProblem {
            refuse(said)
            return .refused(String(localized: "Not sent: \(said)"))
        }

        let query = ADQLBuilder.buildQuery(
            formState: formState,
            resolverCoords: resolverCoords
        )
        // What is typed can make a query CADC refuses: a Radius of 180, or "M31 180deg", went
        // out and was answered HTTP 500 (plan 74 S-B3). The query is the form's own, so the
        // dialect's rules only, not the schema's.
        let problems = ADQLValidator.problems(in: query, schema: nil)
        guard problems.isEmpty else {
            refuse(problems.map(\.localizedSummary).joined(separator: "; "))
            return .refused(String(localized: "Not sent: \(problems.map(\.summary).joined(separator: "; "))"))
        }

        let outcome = await runQuery(query)
        // Only a search that ran is worth finding again.
        if case .completed = outcome {
            let snapshot = formState.toSnapshot()
            if snapshot != SearchFormSnapshot() {
                recentSearchStore.save(RecentSearch(
                    name: snapshot.autoName(), formSnapshot: snapshot, agentAttribution: attribution))
            }
        }
        return outcome
    }

    /// A refused search supersedes the one running, as any newer search does.
    private func refuse(_ said: String) {
        runningQuery?.cancel()
        query.fail(Problem(.refused, said, retry: false))
    }

    /// The Cancel button beside the spinner. Rows already shown stay; a
    /// newer search supersedes an older one on its own.
    func cancelSearch() {
        runningQuery?.cancel()
    }

    /// Runs `query` and shows its rows. The one path the form and the ADQL
    /// editor share, so a cancel or an error means the same in both. `gap`
    /// says why its rows have no publisher ID, when they have none.
    private func runQuery(_ query: String, gap: ADQLIdentifier.Gap? = nil) async -> SearchOutcome {
        runningQuery?.cancel()
        let client = tapClient
        let task = Task { try await client.tapQueryRows(adql: query) }
        runningQuery = task
        // A newer search's Attempt owns the spinner: an older one ending is dropped.
        let attempt = self.query.begin()
        defer { if runningQuery == task { runningQuery = nil } }
        do {
            // The caller's own cancellation reaches the request too.
            let (headers, rows) = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
            try Task.checkCancellation()
            guard !task.isCancelled else {
                self.query.finish(attempt, with: .failure(CancellationError()))
                return .cancelled
            }
            // A newer search's rows, or its refusal, are not overwritten.
            guard self.query.finish(attempt, with: .success(rows.count)) else { return .cancelled }
            resultsModel.loadResults(headers: headers, rows: rows, query: query, maxRec: TAPConfig.maxRecords, gap: gap)
            selectedTab = .results
            return .completed(rows: rows.count)
        } catch {
            if task.isCancelled || error is CancellationError {
                self.query.finish(attempt, with: .failure(CancellationError()))
                return .cancelled
            }
            let message = SearchError.describing(error)
            self.query.finish(attempt, with: .failure(Problem(.other, message)))
            return .failed(message)
        }
    }

    // MARK: - Quick search

    /// Column id → form-mutation action. Single source of truth for both
    /// which columns are quick-search-linkable *and* how their value maps
    /// onto form state. Adding a new quick-search column is one entry here;
    /// there is no second place to forget to update.
    private static let quickSearchActions: [String: @MainActor (SearchFormState, String) -> Void] = [
        "piname":     { state, value in state.piName = value },
        "proposalid": { state, value in state.proposalID = value },
        "targetname": { state, value in
            state.target = value
            // Keep the resolver active so coords can refine; if the user had
            // disabled the resolver entirely, restore the default service.
            if state.resolver == .none { state.resolver = .all }
        },
        "collection": { state, value in
            state.selectedCollections = [value]
            state.clearDataTrainCascade(after: 1)
        },
        "instrument": { state, value in
            state.selectedInstruments = [value]
            state.clearDataTrainCascade(after: 2)
        },
    ]

    /// Columns that can be turned into one-click "narrow by this value"
    /// quick-search links. Derived from ``quickSearchActions`` so the two
    /// can never drift out of sync.
    static var quickSearchableColumnIDs: Set<String> {
        Set(quickSearchActions.keys)
    }

    /// Called when the user clicks a quick-search-linked cell. Maps the
    /// column id to the corresponding form field via ``quickSearchActions``,
    /// overwrites just that field, and re-runs the search. Leaves unrelated
    /// form state alone so the user drills into the current search rather
    /// than starting from scratch.
    @discardableResult
    func quickSearch(columnID: String, rawValue: String, attribution: AgentAttribution? = nil) async -> SearchOutcome? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        guard let apply = Self.quickSearchActions[columnID] else { return nil }
        apply(formState, trimmed)
        // A new target has a new position: the last one's must not be searched.
        if columnID == "targetname" { await resolveTargetNow() }
        return await executeSearch(attribution: attribution)
    }

    // MARK: - Execute Raw ADQL

    /// Runs raw ADQL. `fromEditor` — the editor's Execute, by the person or
    /// an agent — keeps a completed query in Recent Searches; a saved query
    /// run from its list does not.
    @discardableResult
    func executeRawQuery(
        _ adql: String, fromEditor: Bool = false, attribution: AgentAttribution? = nil
    ) async -> SearchOutcome {
        told(await searchADQL(adql, fromEditor: fromEditor, attribution: attribution), from: .adql)
    }

    private func searchADQL(
        _ adql: String, fromEditor: Bool, attribution: AgentAttribution?
    ) async -> SearchOutcome {
        // What the checker is sure CADC would refuse is not sent — from the
        // editor, an assistant or a saved query alike (QA L13: LIMIT went out).
        let problems = ADQLValidator.problems(in: adql, schema: tapSchema.cached)
        guard problems.isEmpty else {
            refuse(problems.map(\.localizedSummary).joined(separator: "; "))
            return .refused(String(localized: "Not sent: \(problems.map(\.summary).joined(separator: "; "))"))
        }
        // Every product query returns its publisher ID (plan 54 B); the
        // editor then shows the query as it ran.
        let checked = identified(adql)
        let outcome = await runQuery(checked.adql, gap: checked.gap)
        if fromEditor, case .completed = outcome {
            recentSearchStore.save(RecentSearch(
                name: RecentSearch.name(forQuery: adql), formSnapshot: SearchFormSnapshot(),
                agentAttribution: attribution, adql: checked.adql))
        }
        return outcome
    }

    /// `adql` as it runs: with its publisher ID when its rows are products
    /// (plan 54 B), read with the schema when it is loaded.
    func identified(_ adql: String) -> ADQLIdentifier.Checked {
        ADQLIdentifier.ensure(adql, schema: tapSchema.cached)
    }

    /// Puts a recent search back where it came from: an editor query into
    /// the editor, a form search into the form.
    func load(_ recent: RecentSearch) {
        if let adql = recent.adql {
            resultsModel.adqlQuery = adql
            query.dismiss()
            selectedTab = .adql
        } else {
            loadFromSnapshot(recent.formSnapshot)
        }
    }

    // MARK: - Save Query

    func saveQuery(_ adql: String) {
        let name = String(localized: "Query — \(SharedFormatters.monthDayShortTime.string(from: Date()))")
        savedQueryStore.save(SavedQuery(name: name, adql: adql))
    }

    // MARK: - Load from Snapshot

    func loadFromSnapshot(_ snapshot: SearchFormSnapshot) {
        resolveTask?.cancel()
        formState.loadFromSnapshot(snapshot)
        resolution = .idle
        query.dismiss()
        selectedTab = .search
        // Re-trigger target resolution if target is set
        if !formState.target.isEmpty && formState.resolver != .none {
            targetChanged()
        }
    }

    // MARK: - Reset

    func resetForm() {
        resolveTask?.cancel()
        formState.reset()
        resolution = .idle
        query.dismiss()
    }
}
