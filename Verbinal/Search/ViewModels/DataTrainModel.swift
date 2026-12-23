// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation

/// Manages the data-train cascade with disk-cached data.
///
/// Concurrency: ``loadData()`` is idempotent and race-safe — the very first
/// call kicks off the fetch task and stores its handle in `inFlightTask`; any
/// subsequent call before completion awaits the same task rather than either
/// racing a second fetch or returning early while rows are still empty.
@Observable
@MainActor
final class DataTrainModel {
    private let dataTrainService: DataTrainService
    /// What the archive holds, in cascade order (tests set it).
    var allRows: [DataTrainRow] = []

    /// Single-flight handle for any in-flight load or refresh. Both
    /// ``loadData()`` and ``refreshData()`` install themselves here so a
    /// concurrent call always *joins* the in-flight operation rather than
    /// starting a second fetch. Without this discipline, a refresh-triggered
    /// cancel + reset to nil would open a race window where a simultaneous
    /// `loadData()` kicks off a parallel performLoad against the service.
    private var inFlightTask: Task<Void, Never>?

    /// Loading, loaded (when), or why not (plan 38): the first load shows a
    /// spinner, a refresh keeps the rows shown, and a background refresh
    /// that fails says nothing — the cached rows still serve.
    private(set) var load: Phase<Date> = .idle
    /// A refresh under way over rows already shown.
    var isRefreshing: Bool { load.isWorking && load.value != nil }
    var lastRefreshed: Date? { load.value }

    init(dataTrainService: DataTrainService) {
        self.dataTrainService = dataTrainService
    }

    /// Load data once per session: returns cached data instantly if available,
    /// then background-refreshes if stale. Concurrent callers share the task.
    func loadData() async {
        if let inFlightTask {
            await inFlightTask.value
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoad()
        }
        inFlightTask = task
        await task.value
    }

    /// Manual refresh — cancels any in-flight load and installs the refresh
    /// as the new in-flight task so a concurrent `loadData()` awaits it
    /// rather than forking a parallel fetch.
    func refreshData() async {
        inFlightTask?.cancel()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performRefresh()
        }
        inFlightTask = task
        await task.value
    }

    // MARK: - Cascade reads

    /// Get filtered options for a specific data-train column index.
    func filteredOptions(
        for columnIndex: Int,
        formState: SearchFormState
    ) -> [String] {
        let all = filteredOptionsByColumn(formState: formState)
        return all.indices.contains(columnIndex) ? all[columnIndex] : []
    }

    /// Every column's options, left to right in one pass: each column's ticks
    /// narrow the rows the next one reads. Deduped and sorted alphabetically.
    func filteredOptionsByColumn(formState: SearchFormState) -> [[String]] {
        var rows = allRows
        return currentSelections(formState).enumerated().map { index, selected in
            let options = Set(rows.compactMap { $0.value(at: index) })
            if !selected.isEmpty {
                let allowed = Set(selected)
                rows = rows.filter { $0.value(at: index).map(allowed.contains) ?? false }
            }
            return options.sorted()
        }
    }

    // MARK: - Cascade mutations

    /// Toggle a value in a data-train column; what it leaves to the right that
    /// no longer goes with it is unticked.
    func toggleValue(_ value: String, at columnIndex: Int, formState: SearchFormState) {
        var current = selection(for: columnIndex, formState: formState)
        if current.contains(value) {
            current.removeAll { $0 == value }
        } else {
            current.append(value)
        }
        setSelection(current, for: columnIndex, formState: formState)
        keepWhatFits(after: columnIndex, formState: formState)
    }

    /// Untick, in each list right of `columnIndex`, what its list no longer
    /// shows. A band ticked after JWST cleared JWST, though JWST is infrared,
    /// and the search ran over every collection (QA 76 S2). With no lists
    /// loaded nothing can be told, and every tick stays; nor do the lists in
    /// `given`, which a call has just set.
    func keepWhatFits(after columnIndex: Int, formState: SearchFormState, given: Set<Int> = []) {
        guard !allRows.isEmpty else { return }
        for index in (columnIndex + 1)..<currentSelections(formState).count where !given.contains(index) {
            let ticked = selection(for: index, formState: formState)
            guard !ticked.isEmpty else { continue }
            let shown = Set(filteredOptions(for: index, formState: formState))
            let kept = ticked.filter(shown.contains)
            if kept != ticked { setSelection(kept, for: index, formState: formState) }
        }
    }

    // MARK: - Private

    private func performLoad() async {
        let attempt = load.begin()
        do {
            let (rows, wasCached) = try await dataTrainService.loadCachedOrFetch()
            let refreshed = await dataTrainService.cacheTimestamp()
            // A refresh that took over keeps its own rows and attempt.
            guard !Task.isCancelled, load.finish(attempt, with: .success(refreshed ?? Date())) else { return }
            allRows = rows
            if wasCached, await dataTrainService.isCacheStale(), !Task.isCancelled {
                await silentRefresh()
            }
        } catch {
            load.finish(attempt, with: .failure(error))
            retryOnNextLoad()
        }
    }

    /// User-triggered refresh — surfaces errors in the UI.
    private func performRefresh() async {
        let attempt = load.begin()
        do {
            let fresh = try await dataTrainService.fetchFresh()
            guard load.finish(attempt, with: .success(Date())) else { return }
            allRows = fresh
        } catch {
            load.finish(attempt, with: .failure(error))
            retryOnNextLoad()
        }
    }

    /// With no rows to show, the next `loadData()` asks again. A cancelled
    /// task was replaced, and leaves its successor's handle alone.
    private func retryOnNextLoad() {
        if allRows.isEmpty, !Task.isCancelled { inFlightTask = nil }
    }

    /// Background stale-cache refresh — failure is silent, because the stale
    /// cache is still usable and the user didn't ask for this.
    private func silentRefresh() async {
        let attempt = load.begin()
        do {
            let fresh = try await dataTrainService.fetchFresh()
            guard load.finish(attempt, with: .success(Date())) else { return }
            allRows = fresh
        } catch {
            // Silent: the stale cache is still usable, and stays as it was.
            load.finish(attempt, with: .failure(CancellationError()))
        }
    }

    /// The ticks of each column, left to right.
    func currentSelections(_ formState: SearchFormState) -> [[String]] {
        [
            formState.selectedBands,
            formState.selectedCollections,
            formState.selectedInstruments,
            formState.selectedFilters,
            formState.selectedCalLevels,
            formState.selectedDataTypes,
            formState.selectedObsTypes,
        ]
    }

    private func selection(for columnIndex: Int, formState: SearchFormState) -> [String] {
        let all = currentSelections(formState)
        guard columnIndex >= 0, columnIndex < all.count else { return [] }
        return all[columnIndex]
    }

    private func setSelection(_ values: [String], for columnIndex: Int, formState: SearchFormState) {
        switch columnIndex {
        case 0: formState.selectedBands = values
        case 1: formState.selectedCollections = values
        case 2: formState.selectedInstruments = values
        case 3: formState.selectedFilters = values
        case 4: formState.selectedCalLevels = values
        case 5: formState.selectedDataTypes = values
        case 6: formState.selectedObsTypes = values
        default: break
        }
    }
}
