// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation

/// Backing model for the Canfar Images dashboard widget.
///
/// Pure read-side display: never launches probes itself. The user
/// triggers discovery via the "Inspect" button on a row OR
/// "More inspection…" in the footer, both of which open the existing
/// `ImageDiscoverySheet` (no UX rework — the sheet does its job).
///
/// Inputs (all live, captured at construction time and refreshed on
/// `reload()`):
///   * Image catalogue from `ImageService` (≈ 110 entries for the
///     typical user).
///   * Last-known outcomes from the `ImageDiscoveryCoordinator`'s
///     manifest store — shown as discovered / failed / unknown
///     status pills.
///   * User's marked-default images per session type from
///     `PortalSettingsService`. Drives the Default tab.
///   * Recent launches from `RecentLaunchStore`. Drives the
///     Popular tab.
///   * The images the person added from the registry
///     (`UserImageStore`), merged into the catalogue. Drives the
///     Added tab.
@Observable
@MainActor
final class CanfarImagesModel: PhaseOwner {

    // MARK: - Dependencies

    private let imageService: ImageService
    private let coordinator: ImageDiscoveryCoordinator?
    private let recentLaunchStore: RecentLaunchStore
    private let portalSettingsService: PortalSettingsService
    private let userImages: UserImageStore?
    private let username: String

    /// The catalogue as the platform lists it, before the added images join
    /// it: loading, loaded, or why not — the last list kept through a reload
    /// and a failure (plan 38).
    private(set) var phase: Phase<[RawImage]> = .idle
    private var catalogue: [RawImage] { phase.value ?? [] }

    // MARK: - State

    /// Selected tab. Default to `.default` so first-time users land
    /// on something curated rather than an empty Popular tab.
    var selectedTab: CanfarImagesTab = .default

    /// Search-bar text — substring filter applied within the tab.
    var searchText: String = ""

    /// All catalogue entries, parsed.
    private(set) var allImages: [ParsedImage] = []

    /// Manifest / failure state per image id, refreshed from the
    /// coordinator's cache. Never populated by this model — it
    /// only reads.
    private(set) var manifestsByID: [String: ImageManifest] = [:]
    private(set) var failureMessagesByID: [String: String] = [:]

    /// The image the person marked as their default, if they have one.
    var userDefaultImageID: String? {
        portalSettingsService.settings(for: username)?.defaultContainerImageID
    }

    /// The Default tab: the person's default, plus the system fallbacks —
    /// the curated "starter" image of each session type.
    var defaultImageIDs: Set<String> {
        let fallbackNames = Set(SessionLaunchModel.defaultImageNames.values)
        var ids = Set(allImages.filter { fallbackNames.contains($0.label) }.map(\.id))
        if let userDefaultImageID { ids.insert(userDefaultImageID) }
        return ids
    }

    /// Image ids that appear in `RecentLaunchStore` (most recent
    /// first). Drives the Popular tab + the row's "recently used"
    /// affordance. Ids are kept verbatim, so launches from the form,
    /// MCP and headless jobs all match the catalogue's.
    var recentImageIDsInOrder: [String] {
        var seen: Set<String> = []
        return recentLaunchStore.launches.map(\.image).filter { seen.insert($0).inserted }
    }

    /// Which read of the cache is the newest: an older one that lands
    /// late is dropped.
    private var cacheReads = 0

    init(
        imageService: ImageService,
        coordinator: ImageDiscoveryCoordinator?,
        recentLaunchStore: RecentLaunchStore,
        portalSettingsService: PortalSettingsService,
        userImages: UserImageStore? = nil,
        username: String
    ) {
        self.imageService = imageService
        self.coordinator = coordinator
        self.recentLaunchStore = recentLaunchStore
        self.portalSettingsService = portalSettingsService
        self.userImages = userImages
        self.username = username
    }

    // MARK: - Lifecycle

    /// Loads the catalogue — at first, and from Reload and Try Again.
    func reload() async {
        guard !phase.isWorking else { return }

        // A failed fetch keeps the last list: the added images and what is
        // cached still show over it.
        _ = await run(\.phase, { try await imageService.getImages() })
        mergeAddedImages()

        // Discovery cache (best effort — coordinator is auth-scoped; nil
        // before login).
        await refreshFromCache()
    }

    /// Pull the latest discovery outcomes from the coordinator —
    /// called whenever the user dismisses the modal so the widget
    /// reflects fresh manifests / failure clears without a full
    /// reload.
    func refreshFromCache() async {
        guard let coordinator else { return }
        await refreshDiscoveryStateFromCache(coordinator)
    }

    /// Keep up with the cache while the card is shown: probes, imports and
    /// clears, an assistant's too.
    func followCache() async {
        guard let coordinator else { return }
        for await _ in coordinator.cacheChanges() {
            await refreshDiscoveryStateFromCache(coordinator)
        }
    }

    /// The added images, by reference — what the card watches to catch up
    /// when one is added or removed.
    var addedImageIDs: [String] { userImages?.images.map(\.id) ?? [] }

    /// Catch up with the added images without fetching the catalogue again.
    func addedImagesChanged() async {
        mergeAddedImages()
        await refreshFromCache()
    }

    private func mergeAddedImages() {
        allImages = (userImages?.merged(into: catalogue) ?? catalogue).map(ImageParser.parse)
    }

    private func isAdded(_ image: ParsedImage) -> Bool { userImages?.contains(image.id) ?? false }

    private func refreshDiscoveryStateFromCache(
        _ coordinator: ImageDiscoveryCoordinator
    ) async {
        cacheReads += 1
        let read = cacheReads
        let outcomes = await coordinator.allOutcomes()
        guard read == cacheReads else { return }
        var manifests: [String: ImageManifest] = [:]
        var failures: [String: String] = [:]
        for image in allImages {
            switch outcomes[image.id] {
            case .success(let m)?:
                manifests[image.id] = m
            case .failure(_, _, let msg, _, _)?:
                failures[image.id] = msg
            case .none:
                break
            }
        }
        manifestsByID = manifests
        failureMessagesByID = failures
    }

    // MARK: - Filtered output

    /// Rows the widget renders for the active tab and search text.
    /// Sorted to put discovered rows first within each tab so the
    /// user's eye lands on actionable content, then by label A→Z —
    /// Popular excepted, which stays most recent first.
    /// One project to show; nil — or one the chosen type has none of — for all.
    var selectedProject: String?

    /// The projects of the images the chosen type shows, most images first
    /// — the card's project row.
    var projects: [(name: String, count: Int)] { Self.projects(in: imagesForActiveTab()) }

    /// The projects among `images`, most images first, then by name.
    nonisolated static func projects(in images: [ParsedImage]) -> [(name: String, count: Int)] {
        Dictionary(grouping: images.filter { !$0.project.isEmpty }, by: \.project)
            .map { (name: $0.key, count: $0.value.count) }
            .sorted { ($0.count, $1.name) > ($1.count, $0.name) }
    }

    /// The project shown: the one chosen, while the chosen type has it.
    var effectiveProject: String? { shownProject(in: imagesForActiveTab()) }

    private func shownProject(in images: [ParsedImage]) -> String? {
        selectedProject.flatMap { chosen in images.contains { $0.project == chosen } ? chosen : nil }
    }

    var filteredRows: [CanfarImageRow] {
        let tabImages = imagesForActiveTab()
        let project = shownProject(in: tabImages)
        let scoped = tabImages.filter { project == nil || $0.project == project }
        let needle = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        let hits = needle.isEmpty
            ? scoped
            : scoped.filter { matches(needle, $0) }

        let userDefault = userDefaultImageID
        let recent = Set(recentImageIDsInOrder)
        let rows = hits.map { image in
            CanfarImageRow(
                image: image,
                manifest: manifestsByID[image.id],
                failureMessage: failureMessagesByID[image.id],
                isUserDefault: image.id == userDefault,
                isRecentlyLaunched: recent.contains(image.id)
            )
        }

        if selectedTab == .popular { return rows }
        return rows.sorted { lhs, rhs in
            // Discovered first, then failed, then unknown.
            if lhs.status != rhs.status {
                return statusOrder(lhs.status) < statusOrder(rhs.status)
            }
            return lhs.image.label.localizedCaseInsensitiveCompare(rhs.image.label) == .orderedAscending
        }
    }

    private func imagesForActiveTab() -> [ParsedImage] {
        switch selectedTab {
        case .default:
            let ids = defaultImageIDs
            return allImages.filter { ids.contains($0.id) }
        case .popular:
            // Preserve recent-order, intersect with current
            // catalogue to drop ids the user has lost access to.
            // The platform may list an image twice.
            let knownByID = Dictionary(allImages.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return recentImageIDsInOrder.compactMap { knownByID[$0] }
        case .mine:
            return allImages.filter(isAdded)
        case .notebook, .desktop, .carta, .firefly, .contributed, .headless:
            guard let key = selectedTab.sessionTypeKey else { return [] }
            return allImages.filter { $0.types.contains(key) }
        }
    }

    private func matches(_ needle: String, _ image: ParsedImage) -> Bool {
        image.label.lowercased().contains(needle) ||
        image.id.lowercased().contains(needle) ||
        image.project.lowercased().contains(needle)
    }

    private func statusOrder(_ s: CanfarImageRow.Status) -> Int {
        switch s {
        case .discovered: return 0
        case .failed: return 1
        case .unknown: return 2
        }
    }

    // MARK: - Counts (for tab badges, "N of M" header)

    /// How many images are visible under each tab. Cheap; recomputed
    /// on every property access via `filteredRows` derivation, but
    /// the tab strip only needs the *unfiltered* counts for badges.
    func count(for tab: CanfarImagesTab) -> Int {
        switch tab {
        case .default:
            let ids = defaultImageIDs
            return allImages.lazy.filter { ids.contains($0.id) }.count
        case .popular:
            let known = Set(allImages.map(\.id))
            return recentImageIDsInOrder.lazy.filter { known.contains($0) }.count
        case .mine:
            return allImages.lazy.filter(isAdded).count
        case .notebook, .desktop, .carta, .firefly, .contributed, .headless:
            guard let key = tab.sessionTypeKey else { return 0 }
            return allImages.lazy.filter { $0.types.contains(key) }.count
        }
    }

    var totalCatalogueCount: Int { allImages.count }
    var discoveredCount: Int { manifestsByID.count }
}
