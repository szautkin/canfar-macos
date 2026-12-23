// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Pin the new `candidatesToProbe` / `allDiscovered` / type-filter
// behaviour on `find_images_with_packages`. The real cache lives
// behind closures; here we inject stubs to verify the shaping logic
// in isolation — the boundary between three orthogonal signals
// (search, catalogue, discovered) and the composed response shape
// the agent sees.

import XCTest
import VerbinalKit
@testable import Verbinal

final class FindImagesWithPackagesShapingTests: XCTestCase {

    /// `withManifest`, when given, is what a store answers an empty query
    /// with — every image probed with a manifest, as `JSONManifestStore.search`
    /// does; else `searchResult` answers every query.
    private func makeTool(
        searchResult: [String] = [],
        catalogue: [(id: String, types: [String])] = [],
        discovered: [String] = [],
        withManifest: [String]? = nil,
        partial: [PartialMatch] = []
    ) -> FindImagesWithPackagesTool {
        FindImagesWithPackagesTool(
            search: { query in query.isEmpty ? (withManifest ?? searchResult) : searchResult },
            catalogue: { catalogue },
            discoveredIDs: { discovered },
            searchPartial: { _, _, _ in partial }
        )
    }

    // MARK: - imageIDs (existing behaviour, regression-pin)

    func testMatchesPassThrough() async throws {
        let tool = makeTool(searchResult: ["a:1", "b:1"])
        let out = try await tool.handle(.init(), context: .test())
        XCTAssertEqual(Set(out.imageIDs), ["a:1", "b:1"])
    }

    // MARK: - candidatesToProbe

    func testEmptyCacheSurfacesAllCatalogueAsCandidates() async throws {
        // Day-one user: nothing probed. Three catalogue entries.
        // All three should appear as `candidatesToProbe`.
        let tool = makeTool(
            searchResult: [],
            catalogue: [
                (id: "img:a", types: ["headless"]),
                (id: "img:b", types: ["headless"]),
                (id: "img:c", types: ["notebook"]),
            ],
            discovered: []
        )
        let out = try await tool.handle(.init(), context: .test())
        XCTAssertEqual(Set(out.candidatesToProbe), ["img:a", "img:b", "img:c"])
        XCTAssertTrue(out.imageIDs.isEmpty)
    }

    func testCandidatesExcludeAlreadyDiscovered() async throws {
        // User has probed img:a; only img:b, img:c remain to probe.
        let tool = makeTool(
            catalogue: [
                (id: "img:a", types: ["headless"]),
                (id: "img:b", types: ["headless"]),
                (id: "img:c", types: ["headless"]),
            ],
            discovered: ["img:a"]
        )
        let out = try await tool.handle(.init(), context: .test())
        XCTAssertEqual(Set(out.candidatesToProbe), ["img:b", "img:c"])
        XCTAssertFalse(out.candidatesToProbe.contains("img:a"))
    }

    func testCandidatesExcludeAlreadyMatched() async throws {
        // img:a matches the query (so it shows up in imageIDs);
        // candidates should suggest the OTHER catalogue entries,
        // not include the match.
        let tool = makeTool(
            searchResult: ["img:a"],
            catalogue: [
                (id: "img:a", types: ["headless"]),
                (id: "img:b", types: ["headless"]),
            ],
            discovered: ["img:a"]
        )
        let out = try await tool.handle(.init(), context: .test())
        XCTAssertEqual(out.imageIDs, ["img:a"])
        XCTAssertEqual(out.candidatesToProbe, ["img:b"],
            "candidatesToProbe must not duplicate the match list")
    }

    func testCandidatesAreSortedForStableOrder() async throws {
        // Stable ordering across calls — agents comparing
        // responses shouldn't see candidates flip turn-to-turn.
        let tool = makeTool(
            catalogue: [
                (id: "z:1", types: ["headless"]),
                (id: "a:1", types: ["headless"]),
                (id: "m:1", types: ["headless"]),
            ]
        )
        let out = try await tool.handle(.init(), context: .test())
        XCTAssertEqual(out.candidatesToProbe, ["a:1", "m:1", "z:1"])
    }

    func testCandidatesCappedAtTen() async throws {
        // The cap protects responses from flooding the agent's
        // context. 15 catalogue entries → 10 candidates max.
        let catalogue = (1...15).map { i in
            (id: String(format: "img:%02d", i), types: ["headless"])
        }
        let tool = makeTool(catalogue: catalogue)
        let out = try await tool.handle(.init(), context: .test())
        XCTAssertEqual(out.candidatesToProbe.count, 10)
        // Sorted, so the first 10 alphabetically.
        XCTAssertEqual(out.candidatesToProbe.first, "img:01")
    }

    // MARK: - type filter

    func testTypeFilterScopesCandidatesToMatchingTypes() async throws {
        let tool = makeTool(
            catalogue: [
                (id: "head:a", types: ["headless"]),
                (id: "note:a", types: ["notebook"]),
                (id: "head:b", types: ["headless"]),
            ]
        )
        var args = FindImagesWithPackagesTool.Args()
        args.type = "headless"
        let out = try await tool.handle(args, context: .test())
        XCTAssertEqual(Set(out.candidatesToProbe), ["head:a", "head:b"],
            "notebook image must not appear in headless candidates")
    }

    func testTypeFilterScopesAllDiscoveredAndCoverage() async throws {
        // User has probed 1 headless + 1 notebook. When
        // `type: "headless"` is set, `allDiscovered` and the
        // coverage block must report only the headless slice.
        let tool = makeTool(
            catalogue: [
                (id: "head:a", types: ["headless"]),
                (id: "head:b", types: ["headless"]),
                (id: "note:a", types: ["notebook"]),
            ],
            discovered: ["head:a", "note:a"],
            withManifest: ["head:a", "note:a"]
        )
        var args = FindImagesWithPackagesTool.Args()
        args.type = "headless"
        let out = try await tool.handle(args, context: .test())
        XCTAssertEqual(out.allDiscovered, ["head:a"],
            "type filter must scope allDiscovered too")
        XCTAssertEqual(out.coverage.total, 2,
            "type-filtered coverage.total must be only headless catalogue entries")
        XCTAssertEqual(out.coverage.discovered, 1)
    }

    /// QA 79, 79-K-5: the card said 222 of 448 discovered, the tool 299 —
    /// it counted failed probes and images gone from the catalogue.
    func testCoverageCountsTheCataloguesImagesWithAManifestAsTheCardDoes() async throws {
        let tool = makeTool(
            searchResult: ["a"],
            catalogue: [(id: "a", types: ["notebook"]), (id: "b", types: ["notebook"]), (id: "c", types: ["notebook"])],
            discovered: ["a", "b", "gone"],
            withManifest: ["a", "gone"]
        )
        var args = FindImagesWithPackagesTool.Args()
        args.python = ["astropy"]
        let out = try await tool.handle(args, context: .test())
        XCTAssertEqual(out.coverage.total, 3)
        XCTAssertEqual(out.coverage.discovered, 1, "b failed, and gone is not in the catalogue")
        XCTAssertEqual(out.coverage.matching, 1)
    }

    func testTypeFilterIsCaseInsensitive() async throws {
        let tool = makeTool(
            catalogue: [(id: "head:a", types: ["Headless"])]
        )
        var args = FindImagesWithPackagesTool.Args()
        args.type = "headless"
        let out = try await tool.handle(args, context: .test())
        XCTAssertEqual(out.candidatesToProbe, ["head:a"],
            "type filter must match case-insensitively against the manifest's `types`")
    }

    // MARK: - allDiscovered

    func testAllDiscoveredReturnsEveryProbedImage() async throws {
        let tool = makeTool(
            searchResult: ["a:1"],  // only a:1 matches the query
            catalogue: [
                (id: "a:1", types: ["headless"]),
                (id: "b:1", types: ["headless"]),
            ],
            discovered: ["a:1", "b:1"],  // both probed
            withManifest: ["a:1", "b:1"]
        )
        var args = FindImagesWithPackagesTool.Args()
        args.python = ["numpy"]
        let out = try await tool.handle(args, context: .test())
        XCTAssertEqual(out.imageIDs, ["a:1"], "matches stay scoped to the query")
        XCTAssertEqual(Set(out.allDiscovered), ["a:1", "b:1"],
            "allDiscovered surfaces probed-but-not-matching too — the agent's existing knowledge")
    }

    // MARK: - empty-catalogue degraded mode

    func testEmptyCatalogueDoesNotCrash() async throws {
        // Pre-auth or auth-failed: catalogue closure returns empty.
        // Tool must still produce a coherent response.
        let tool = makeTool()
        let out = try await tool.handle(.init(), context: .test())
        XCTAssertEqual(out.coverage.total, 0)
        XCTAssertTrue(out.candidatesToProbe.isEmpty)
        XCTAssertTrue(out.allDiscovered.isEmpty)
    }

    // MARK: - partialMatches

    private func near(_ ids: [String]) -> [PartialMatch] {
        ids.map { PartialMatch(imageID: $0, score: 0.5, missing: ["numpy"]) }
    }

    func testNearMissesAreGivenOfTheAskedTypeAndAtMostFive() async throws {
        let headless = (1...6).map { "img:\($0)" }
        let tool = makeTool(catalogue: headless.map { (id: $0, types: ["headless"]) } + [(id: "img:nb", types: ["notebook"])],
                            partial: near(["img:nb"] + headless))
        let out = try await tool.handle(.init(python: ["numpy"], type: "headless"), context: .test())
        XCTAssertEqual(out.partialMatches.map(\.imageID), Array(headless.prefix(5)))
        XCTAssertEqual(out.partialMatches.first?.score, 0.5)
        XCTAssertEqual(out.partialMatches.first?.missing, ["numpy"])
    }

    func testNoNearMissesWhenSomethingMatchesOrNothingWasAsked() async throws {
        let matched = makeTool(searchResult: ["img:a"], partial: near(["img:b"]))
        let hit = try await matched.handle(.init(python: ["numpy"]), context: .test())
        XCTAssertTrue(hit.partialMatches.isEmpty)
        let nothingAsked = try await makeTool(partial: near(["img:b"])).handle(.init(), context: .test())
        XCTAssertTrue(nothingAsked.partialMatches.isEmpty)
    }
}
