// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// Smoke tests for ``NetworkPathMonitor``. Real `NWPathMonitor` requires
/// the system network stack and produces non-deterministic timing under
/// CI; we cover invariants that don't depend on actual network state:
/// idempotent start/stop and the change-counter contract.
@MainActor
final class NetworkPathMonitorTests: XCTestCase {

    func testInitialStateIsUnknown() {
        let monitor = NetworkPathMonitor()
        XCTAssertEqual(monitor.connectivity, .unknown)
        XCTAssertEqual(monitor.changeCount, 0)
    }

    /// Updates arrive on the main queue: none before this test lets it run.
    func testStartIsIdempotent() {
        let monitor = NetworkPathMonitor()
        monitor.start()
        monitor.start()
        XCTAssertEqual(monitor.changeCount, 0)
        monitor.stop()
    }

    func testStopAfterStart() {
        let monitor = NetworkPathMonitor()
        monitor.start()
        monitor.stop()
        XCTAssertEqual(monitor.connectivity, .unknown)
        XCTAssertEqual(monitor.changeCount, 0)
    }

    func testOnlyAChangeIsCounted() {
        let monitor = NetworkPathMonitor()
        monitor.apply(.satisfied, on: .wifi, names: ["en0"])
        XCTAssertEqual(monitor.connectivity, .satisfied)
        XCTAssertEqual(monitor.changeCount, 1)
        monitor.apply(.satisfied, on: .wifi, names: ["en0"])
        XCTAssertEqual(monitor.changeCount, 1, "the same path again")
        // A VPN comes up under an unchanged Wi-Fi.
        monitor.apply(.satisfied, on: .wifi, names: ["en0", "utun4"])
        XCTAssertEqual(monitor.changeCount, 2)
        monitor.apply(.unsatisfied, on: .wifi, names: ["en0", "utun4"])
        XCTAssertEqual(monitor.connectivity, .unsatisfied)
        XCTAssertEqual(monitor.changeCount, 3)
    }

    func testEveryInterfaceChangeIsCounted() {
        let monitor = NetworkPathMonitor()
        for (count, interface) in [NetworkPathMonitor.Interface.wifi, .wired, .cellular, .loopback, .other].enumerated() {
            monitor.apply(.satisfied, on: interface, names: ["en0"])
            XCTAssertEqual(monitor.interface, interface)
            XCTAssertEqual(monitor.changeCount, count + 1)
        }
    }
}
