// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal
@testable import VerbinalKit

/// Coverage for `HeadlessJobInfoPopover`'s formatting helpers and
/// for the `HeadlessMonitorModel.deletingJobIDs` set used by the
/// row's in-flight indicator.
///
/// 2026-05-19 addition: the popover replaces right-click as the
/// primary "show job details" affordance. Pinning the formatters
/// here so a future format-string change doesn't silently break
/// what users see when they click the info icon.
final class HeadlessJobInfoPopoverTests: XCTestCase {

    // MARK: - CPU formatting

    func testFormatCPUEmptyIsEnDash() {
        XCTAssertEqual(HeadlessJobInfoPopover.formatCPU(""), "—")
    }

    func testFormatCPUSingleIsSingular() {
        XCTAssertEqual(HeadlessJobInfoPopover.formatCPU("1"), "1 core")
    }

    func testFormatCPUMultipleIsPlural() {
        XCTAssertEqual(HeadlessJobInfoPopover.formatCPU("4"), "4 cores")
    }

    // MARK: - Memory formatting

    func testFormatMemoryEmptyIsEnDash() {
        XCTAssertEqual(HeadlessJobInfoPopover.formatMemory(""), "—")
    }

    func testFormatMemoryPassesThroughKubernetesUnit() {
        // Skaha returns memory with the K8s suffix ("4Gi", "512Mi").
        // Integer prefixes round-trip unchanged.
        XCTAssertEqual(HeadlessJobInfoPopover.formatMemory("4Gi"), "4Gi")
        XCTAssertEqual(HeadlessJobInfoPopover.formatMemory("512Mi"), "512Mi")
    }

    /// 2026-05-19 user-reported: Skaha echoes a clean `ram=1`
    /// request back as `"1.07Gi"` (1 GiB binary ≈ 1.073 GB
    /// decimal — the precision noise leaks through K8s's unit
    /// conversion). The user asked for 1; they should see 1.
    func testFormatMemoryRoundsNoisyFractionalGigabytes() {
        XCTAssertEqual(HeadlessJobInfoPopover.formatMemory("1.07Gi"), "1Gi",
                       "user-requested 1 GB must surface as 1Gi, not 1.07Gi")
        XCTAssertEqual(HeadlessJobInfoPopover.formatMemory("4.29Gi"), "4Gi")
        XCTAssertEqual(HeadlessJobInfoPopover.formatMemory("8.59Gi"), "9Gi",
                       "rounds to nearest integer, not floor")
    }

    func testFormatMemoryPlainNumberRoundsToInt() {
        // Some Skaha responses omit the suffix entirely.
        XCTAssertEqual(HeadlessJobInfoPopover.formatMemory("1.07"), "1")
        XCTAssertEqual(HeadlessJobInfoPopover.formatMemory("1"), "1")
    }

    func testFormatMemoryUnparseablePassesThrough() {
        // Defensive: if Skaha returns something we don't
        // recognise, echo the raw string rather than silently
        // dropping the field.
        XCTAssertEqual(HeadlessJobInfoPopover.formatMemory("weird-format"), "weird-format")
    }

    // MARK: - GPU formatting

    func testFormatGPUEmptyIsNone() {
        XCTAssertEqual(HeadlessJobInfoPopover.formatGPU(""), "None")
    }

    func testFormatGPUZeroIsNone() {
        // "0" must not appear in the UI — agents that don't pass
        // a GPU still get the value as "0" from Skaha, and
        // showing "0 GPUs" reads as "the system tried to give me
        // zero, why?" — "None" is the correct semantic.
        XCTAssertEqual(HeadlessJobInfoPopover.formatGPU("0"), "None")
    }

    func testFormatGPUSingleIsSingular() {
        XCTAssertEqual(HeadlessJobInfoPopover.formatGPU("1"), "1 GPU")
    }

    func testFormatGPUMultipleIsPlural() {
        XCTAssertEqual(HeadlessJobInfoPopover.formatGPU("2"), "2 GPUs")
    }

    // MARK: - Timestamp formatting

    func testFormatTimeEmptyIsEnDash() {
        XCTAssertEqual(HeadlessJobInfoPopover.formatTime(""), "—")
    }

    /// Renders the expected output through the same
    /// `.formatted(date: .abbreviated, time: .shortened)` path the popover
    /// uses, so the assert holds in any host locale ("May 19, 2026" vs
    /// "19 mai 2026") and time zone.
    private func expectedAbbreviated(_ iso: String) -> String {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime]
        guard let date = parser.date(from: iso) else {
            XCTFail("Setup parse failed for \(iso)")
            return ""
        }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    func testFormatTimeParsesISO8601() {
        let result = HeadlessJobInfoPopover.formatTime("2026-05-19T15:30:00Z")
        XCTAssertEqual(result, expectedAbbreviated("2026-05-19T15:30:00Z"))
    }

    func testFormatTimeParsesFractionalSeconds() {
        // Skaha sometimes returns timestamps with ms precision.
        // The formatter should accept both shapes (the fraction is
        // dropped by the shortened time style, so the expected
        // rendering matches the fraction-less instant).
        let result = HeadlessJobInfoPopover.formatTime("2026-05-19T15:30:00.123Z")
        XCTAssertEqual(result, expectedAbbreviated("2026-05-19T15:30:00Z"))
    }

    func testFormatTimeUnparseableEchoesRaw() {
        // Defensive: if Skaha changes its format we'd rather show
        // the raw string than silently drop the field. The user
        // sees "weird-format-here" and can file a bug.
        let weird = "not-a-timestamp"
        XCTAssertEqual(HeadlessJobInfoPopover.formatTime(weird), weird)
    }

    // MARK: - Model: deletingJobIDs set

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    /// Deletes job "j1" through the model, the platform answering the delete
    /// with `status`: the row is in flight until the answer, and not after.
    @MainActor
    private func delete(answering status: Int) async throws -> HeadlessMonitorModel {
        let asked = Locked(false)
        let answer = DispatchSemaphore(value: 0)
        MockURLProtocol.requestHandler = { request in
            var code = 200
            if request.httpMethod == "DELETE" {
                asked.set(true)
                _ = answer.wait(timeout: .now() + 10)
                code = status
            }
            return (HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!,
                    Data("[]".utf8))
        }
        let model = HeadlessMonitorModel(
            headlessService: HeadlessService(network: NetworkClient(session: MockURLProtocol.mockSession())),
            happenings: Observers())
        XCTAssertTrue(model.deletingJobIDs.isEmpty, "no row in flight before a delete")
        let deleting = Task { await model.deleteJob(id: "j1") }
        for _ in 0..<500 where !asked.value { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(asked.value, "the delete was sent")
        XCTAssertEqual(model.deletingJobIDs, ["j1"])
        answer.signal()
        await deleting.value
        XCTAssertTrue(model.deletingJobIDs.isEmpty)
        return model
    }

    @MainActor
    func testADeletedJobIsInFlightOnlyUntilAnswered() async throws {
        let model = try await delete(answering: 200)
        XCTAssertNil(model.load.problem)
    }

    @MainActor
    func testAFailedDeleteLeavesNoRowInFlightAndSaysSo() async throws {
        let model = try await delete(answering: 500)
        XCTAssertNotNil(model.load.problem)
    }

    /// A bare number is decimal GB of a request made in GiB, as the session card reads it; a number
    /// too large for a whole one is echoed, not trapped on.
    func testFormatMemoryReadsABareNumberAsTheCardsDoAndNeverTraps() {
        XCTAssertEqual(HeadlessJobInfoPopover.formatMemory("9.66"), "9")
        XCTAssertEqual(HeadlessJobInfoPopover.formatMemory("99999999999999999999Gi"), "99999999999999999999Gi")
    }

    func testFormatGPUAndCPUReadPaddedAndDecimalCounts() {
        XCTAssertEqual(HeadlessJobInfoPopover.formatGPU("0.0"), "None")
        XCTAssertEqual(HeadlessJobInfoPopover.formatCPU(" 1.0 "), "1 core")
    }
}
