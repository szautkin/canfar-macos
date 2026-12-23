// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import OracleKit

/// Collects the failures XCTest reports, for a test that fails on purpose.
final class ReportedIssues: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [String] = []
    var messages: [String] { lock.withLock { kept } }
    /// Keeps `message` if it is the first: the one failure that is expected.
    func takeFirst(_ message: String) -> Bool {
        lock.withLock {
            guard kept.isEmpty else { return false }
            kept.append(message)
            return true
        }
    }
}

/// Plan 95 tier 0: a failure's replay line runs the same history again, the
/// environment sets how a law runs, and a failing law fails its test with
/// what a person needs to act on it.
final class ReplayTests: XCTestCase {
    private let law = OracleRunnerTests.storeLaw

    func testTheReplayOfAHistorySeedFindsTheSameSmallestHistory() async {
        let first = await Oracle.evaluate(law, histories: StoreStep.histories, config: OracleConfig(seed: 5, runs: 200),
                                          OracleRunnerTests.storeHolds)
        guard let failure = first.failure, let seed = failure.historySeed else {
            return XCTFail("the leaky store fails its law")
        }
        let config = OracleConfig.make(for: law, environment: ["ORACLE_LAW": law.id, "ORACLE_REPLAY": hex(seed)])
        XCTAssertEqual(config.replay, seed)

        let again = await Oracle.evaluate(law, histories: StoreStep.histories, config: config,
                                          OracleRunnerTests.storeHolds)
        XCTAssertEqual(again.ran, 1, "only the history replayed")
        XCTAssertEqual(again.failure?.history, failure.history)
        XCTAssertEqual(again.failure?.kind, failure.kind)
        XCTAssertEqual(again.failure?.historySeed, seed)
    }

    func testTheEnvironmentSetsHowALawRuns() {
        let a = OracleLaw("a", "For every a, a.", authority: "OracleKit's own tests")
        XCTAssertEqual(OracleConfig.make(for: a, environment: [:]), OracleConfig(seed: 0xAF63_DC4C_8601_EC8C, runs: 200))
        XCTAssertEqual(OracleConfig.make(for: a, environment: ["ORACLE_SEED": "0x10", "ORACLE_RUNS": "5000",
                                                               "ORACLE_SHRINK": "0"]),
                       OracleConfig(seed: 16, runs: 5000, shrinkBudget: 0))
        XCTAssertEqual(OracleConfig.make(for: a, environment: ["ORACLE_SEED": "42"]).seed, 42)
        XCTAssertTrue(OracleConfig.make(for: a, environment: ["ORACLE_SEED": "random"]).seedIsRandom)
        XCTAssertEqual(OracleConfig.make(for: a, environment: ["ORACLE_REPLAY": "0x1"]).replay, 1)
        XCTAssertNil(OracleConfig.make(for: a, environment: ["ORACLE_LAW": "b", "ORACLE_REPLAY": "0x1"]).replay,
                     "a replay of another law's history")
    }

    /// A slow law keeps its shrink short; the environment still says last.
    func testALawGivesItsOwnRunsAndShrinkBudget() {
        let a = OracleLaw("a", "For every a, a.", authority: "OracleKit's own tests")
        XCTAssertEqual(OracleConfig.make(for: a, runs: 12, shrinkBudget: 40, environment: [:]),
                       OracleConfig(seed: 0xAF63_DC4C_8601_EC8C, runs: 12, shrinkBudget: 40))
        XCTAssertEqual(OracleConfig.make(for: a, runs: 12, shrinkBudget: 40,
                                         environment: ["ORACLE_RUNS": "3", "ORACLE_SHRINK": "500"]),
                       OracleConfig(seed: 0xAF63_DC4C_8601_EC8C, runs: 3, shrinkBudget: 500))
    }

    /// A value that cannot be read stops the law with why, instead of
    /// running something nobody asked for.
    func testAValueThatCannotBeReadStopsTheLaw() async {
        let config = OracleConfig.make(for: law, environment: ["ORACLE_RUNS": "many", "ORACLE_SEED": "0xZZ"])
        let why = "ORACLE_SEED=0xZZ is not a number, 0x hex, or \"random\"; ORACLE_RUNS=many is not a count above 0"
        XCTAssertEqual(config.problem, why)

        var runs = 0
        let outcome = await Oracle.evaluate(law, histories: StoreStep.histories, config: config) { _, _ in runs += 1 }
        XCTAssertEqual(outcome.failure?.kind, .refused(why))
        XCTAssertEqual(outcome.ran, 0)
        XCTAssertEqual(runs, 0)
    }

    func testTheReplayLineForAKitTest() {
        let identity = OracleTestIdentity(file: "/Users/x/canfar-mac/shared/VerbinalKit/Tests/OracleKitTests/ReplayTests.swift",
                                          module: "OracleKitTests", testClass: "ReplayTests", method: "testX")
        XCTAssertEqual(OracleReplay.command(lawID: "store.holds", historySeed: 0x2A, identity: identity),
                       "ORACLE_LAW='store.holds' ORACLE_REPLAY=0x000000000000002a "
                           + "swift test --package-path shared/VerbinalKit --filter 'OracleKitTests.ReplayTests/testX$'")
        XCTAssertEqual(OracleReplay.command(lawID: "store.holds", historySeed: nil, identity: identity),
                       "swift test --package-path shared/VerbinalKit --filter 'OracleKitTests.ReplayTests/testX$'")
    }

    func testAQuoteInALawsIdStaysInsideItsQuotes() {
        let identity = OracleTestIdentity(file: "/x/VerbinalTests/A.swift", module: "VerbinalTests",
                                          testClass: "A", method: "testX")
        XCTAssertTrue(OracleReplay.command(lawID: "a note's tags", historySeed: 1, identity: identity)
            .hasPrefix("TEST_RUNNER_ORACLE_LAW='a note'\\''s tags' "))
    }

    func testTheReplayLineForAnAppTest() {
        let identity = OracleTestIdentity(file: "/Users/x/canfar-mac/VerbinalTests/SyncOracleTests.swift",
                                          module: "VerbinalTests", testClass: "SyncOracleTests", method: "testNothingIsLost")
        XCTAssertEqual(OracleReplay.command(lawID: "sync.no-lost-write", historySeed: 0xFF, identity: identity),
                       "TEST_RUNNER_ORACLE_LAW='sync.no-lost-write' TEST_RUNNER_ORACLE_REPLAY=0x00000000000000ff "
                           + "xcodebuild test -project Verbinal.xcodeproj -scheme Verbinal -destination 'platform=macOS' "
                           + "-only-testing:VerbinalTests/SyncOracleTests/testNothingIsLost")
    }

    func testATestIsNamedAsXCTestRunsIt() {
        let identity = OracleTestIdentity(self, file: #filePath)
        XCTAssertEqual(identity.module, "OracleKitTests")
        XCTAssertEqual(identity.testClass, "ReplayTests")
        XCTAssertEqual(identity.method, "testATestIsNamedAsXCTestRunsIt")
    }

    /// A failing law fails its test once, with the law, its authority, the
    /// smallest history step by step, and a replay line for this very test.
    func testAFailingLawFailsItsTestWithAReport() async {
        let reported = ReportedIssues()
        let options = XCTExpectedFailure.Options()
        options.issueMatcher = { issue in
            // Only the law's own failure: the assertions below quote the report, and must be able to fail.
            issue.compactDescription.contains("does not hold") && reported.takeFirst(issue.compactDescription)
        }
        XCTExpectFailure("the store is wrong on purpose", options: options)

        await Oracle.run(law, in: self, histories: StoreStep.histories, runs: 200, OracleRunnerTests.storeHolds)

        XCTAssertEqual(reported.messages.count, 1)
        let report = reported.messages.first ?? ""
        XCTAssertTrue(report.contains("Law \"store.holds-the-last-write\" does not hold: For every history"), report)
        XCTAssertTrue(report.contains("Authority: OracleKit's own tests (plan 95 tier 0)"), report)
        XCTAssertTrue(report.contains("Violation: the store's values"), report)
        // Two steps, keys 0 and 1: which of the two is set depends on the history first found.
        XCTAssertTrue(report.contains("  1. set 0 = 0\n  2. remove 1") || report.contains("  1. set 1 = 0\n  2. remove 0"),
                      report)
        XCTAssertTrue(report.contains("ORACLE_LAW='store.holds-the-last-write' ORACLE_REPLAY=0x"), report)
        XCTAssertTrue(report.contains("--filter 'OracleKitTests.ReplayTests/testAFailingLawFailsItsTestWithAReport$'"),
                      report)
    }

    /// Two laws in one file cannot share an id: a replay line could not
    /// tell them apart. Two files can.
    func testTwoLawsInOneFileCannotShareAnId() {
        let registry = OracleLawRegistry()
        let lost = OracleLaw("sync.no-lost-write", "For every history, nothing is lost.", authority: "plan 45")
        let agree = OracleLaw("sync.no-lost-write", "For every history, the Macs agree.", authority: "plan 45")
        XCTAssertNil(registry.register(lost, file: "/a/SyncOracleTests.swift"))
        XCTAssertNil(registry.register(lost, file: "/a/SyncOracleTests.swift"), "the same law, run again")
        XCTAssertEqual(registry.register(agree, file: "/a/SyncOracleTests.swift"),
                       "Two laws in SyncOracleTests.swift share the id \"sync.no-lost-write\": \"For every history, "
                           + "nothing is lost.\" and \"For every history, the Macs agree.\". A replay line could not "
                           + "tell them apart.")
        XCTAssertNil(registry.register(agree, file: "/a/OtherOracleTests.swift"))
    }
}
