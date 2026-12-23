// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import VerbinalKit

/// Ticket 007: ToolFailureReason.description must bound the user/server-
/// supplied strings it interpolates (so overlong/noisy input can't bloat or
/// leak verbatim onto the MCP wire), while auditTag stays stable and free of
/// any interpolated input.
final class ToolFailureReasonTests: XCTestCase {

    /// Longer than every clip: a refusal in the app's words and a service's
    /// reason keep 500 (plan 36 2.6, QA 80 80-T-1), the others 200 or less.
    private let huge = String(repeating: "A", count: 1000)

    /// Every case, those that carry words carrying `text`. A new case stops `tag(of:)` compiling: add it here too.
    private func every(_ text: String) -> [ToolFailureReason] {
        [.invalidArgument(text), .unknownTarget(text), .targetNotResolved(text), .unsupportedIdScheme(text),
         .planePublisherIdNotSupported(text), .authRequired, .perTurnProposalCapExceeded(limit: 8), .backendError(text),
         .notImplemented, .previewNotFound(text), .previewTooLarge(5_000_000), .upstreamTimeout(text),
         .contentTypeMismatch(text), .notReadable(text), .observationNotFound(id: text, localPath: nil),
         .observationNotFound(id: "id", localPath: text), .payloadTooLarge(bytes: 1, message: text), .sessionRequired,
         .sessionDeclined, .sessionEnded(why: text), .notOpen(text)]
    }

    private func tag(of reason: ToolFailureReason) -> String {
        switch reason {
        case .invalidArgument: "invalidArgument"
        case .unknownTarget: "unknownTarget"
        case .targetNotResolved: "targetNotResolved"
        case .unsupportedIdScheme: "unsupportedIdScheme"
        case .planePublisherIdNotSupported: "planePublisherIdNotSupported"
        case .authRequired: "authRequired"
        case .perTurnProposalCapExceeded: "perTurnProposalCapExceeded"
        case .backendError: "backendError"
        case .notImplemented: "notImplemented"
        case .previewNotFound: "previewNotFound"
        case .previewTooLarge: "previewTooLarge"
        case .upstreamTimeout: "upstreamTimeout"
        case .contentTypeMismatch: "contentTypeMismatch"
        case .notReadable: "notReadable"
        case .observationNotFound: "observationNotFound"
        case .payloadTooLarge: "payloadTooLarge"
        case .sessionRequired: "sessionRequired"
        case .sessionDeclined: "sessionDeclined"
        case .sessionEnded: "sessionEnded"
        case .notOpen: "notOpen"
        }
    }

    func testDescriptionTruncatesOverlongInput() {
        for (reason, short) in zip(every(huge), every("x")) where reason != short {
            let desc = reason.description
            XCTAssertTrue(desc.contains("… (truncated)"), "\(reason.auditTag) should truncate overlong input")
            // The raw run must not appear verbatim.
            XCTAssertFalse(desc.contains(huge), "\(reason.auditTag) leaked the full input")
        }
    }

    func testDescriptionLeavesShortInputIntact() {
        XCTAssertEqual(ToolFailureReason.unknownTarget("M31").description, "unknownTarget: M31")
        XCTAssertFalse(ToolFailureReason.backendError("timeout").description.contains("truncated"))
    }

    func testAuditTagNeverInterpolatesInput() {
        // Regression guard: the audit tag is a stable, PII-free token.
        for reason in every(huge) {
            XCTAssertEqual(reason.auditTag, tag(of: reason))
        }
    }

    /// A refusal's way on comes after the path it names: at 200 characters
    /// "Copy the file into Downloads…" was cut (QA 80, 80-T-1).
    func testARefusalWithAPathKeepsItsWayOn() {
        let path = "/Users/someone/projects/canfar-mac/docs/plans/80-qa/" + String(repeating: "deeper/", count: 10) + "README.md"
        let words = "Verbinal cannot read '\(path)': it is outside the app sandbox. Only ~/Downloads and folders the person "
            + "has granted are readable. Copy the file into Downloads, or ask the person to grant its folder in Storage, then retry."
        XCTAssertGreaterThan(words.count, 300)
        for reason in [ToolFailureReason.notReadable(words), .invalidArgument(words), .unknownTarget(words)] {
            XCTAssertTrue(reason.description.hasSuffix("then retry."), reason.description)
        }
    }

    func testClipBoundary() {
        XCTAssertEqual(ToolFailureReason.clip("short", max: 10), "short")
        let exactly = String(repeating: "x", count: 10)
        XCTAssertEqual(ToolFailureReason.clip(exactly, max: 10), exactly, "at-limit input is not truncated")
        XCTAssertTrue(ToolFailureReason.clip(String(repeating: "x", count: 11), max: 10).hasSuffix("… (truncated)"))
    }

    /// "Nothing is open" is not a name the resolvers missed: it reads as
    /// what it is (plan 55). A target name keeps its resolver advice.
    func testNothingOpenIsNotAnUnresolvedName() {
        let none = ToolFailureReason.notOpen("No cube is open in the Cube Viewer — open one first")
        XCTAssertEqual(none.description, "notOpen: No cube is open in the Cube Viewer — open one first")
        XCTAssertFalse(none.description.contains("NED"))
        XCTAssertEqual(none.auditTag, "notOpen")
        XCTAssertTrue(ToolFailureReason.targetNotResolved("M31x").description.contains("NED, SIMBAD or VizieR"))
    }
}
