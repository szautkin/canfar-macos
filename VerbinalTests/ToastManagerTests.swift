// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

@MainActor
final class ToastManagerTests: XCTestCase {

    func testShowSetsMessage() {
        let toast = ToastManager()
        toast.show("Hello")
        XCTAssertEqual(toast.message, "Hello")
        XCTAssertFalse(toast.isError)
    }

    func testShowErrorFlag() {
        let toast = ToastManager()
        toast.show("Failed", isError: true)
        XCTAssertEqual(toast.message, "Failed")
        XCTAssertTrue(toast.isError)
    }

    func testDismissClearsMessage() {
        let toast = ToastManager()
        toast.show("Hello")
        toast.dismiss()
        XCTAssertNil(toast.message)
    }

    func testShowReplacesExisting() {
        let toast = ToastManager()
        toast.show("First")
        toast.show("Second")
        XCTAssertEqual(toast.message, "Second")
    }

    func testAPlainToastAfterAnErrorIsNoError() {
        let toast = ToastManager()
        defer { toast.dismiss() }
        toast.show("Failed", isError: true)
        toast.show("Saved")
        XCTAssertFalse(toast.isError)
    }

    func testAToastGoesAfterItsDuration() async throws {
        let toast = ToastManager()
        toast.show("Hello", duration: 0.05)
        try await gone(toast)
    }

    func testAReplacedToastsTimerDoesNotTakeTheNextOne() async throws {
        let toast = ToastManager(), later = ToastManager()
        defer { toast.dismiss() }
        toast.show("First", duration: 0.05)
        toast.show("Second", duration: 60)
        // A toast that lasts longer has gone: the first's time has passed.
        later.show("Sentinel", duration: 0.3)
        try await gone(later)
        XCTAssertEqual(toast.message, "Second")
    }

    private func gone(_ toast: ToastManager) async throws {
        for _ in 0..<500 where toast.message != nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertNil(toast.message, "still showing after its time")
    }

    func testAToastDoesNotKeepItsManagerAlive() {
        weak var gone: ToastManager?
        do {
            let toast = ToastManager()
            toast.show("Hello", duration: 60)
            gone = toast
        }
        XCTAssertNil(gone)
    }
}
