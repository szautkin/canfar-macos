// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation

/// One resource's load: how much is in use, of how much (plan 41). There is
/// none unless the platform reported a total.
struct ResourceLoad: Equatable, Sendable {
    let used: Double
    let total: Double

    init?(used: Double, total: Double) {
        guard total.isFinite, used.isFinite, total > 0, used >= 0 else { return nil }
        self.used = min(used, total)
        self.total = total
    }

    var free: Double { total - used }

    /// The share in use, 0 to 100.
    var percent: Double { used / total * 100 }
}

@Observable
@MainActor
final class PlatformLoadModel: PhaseOwner {
    private let platformService: PlatformService

    /// Loading, loaded (when), or why not (plan 38); what loaded last stays.
    private(set) var load: Phase<Date> = .idle

    /// Each refresh decides them again: a resource the stats leave out has
    /// none, and GPUs light up at the first refresh that has them (plan 41).
    private(set) var cpu: ResourceLoad?
    private(set) var ram: ResourceLoad?
    private(set) var gpu: ResourceLoad?

    // Instances
    var totalInstances: Int = 0
    var sessionInstances: Int = 0
    var desktopAppInstances: Int = 0
    var headlessInstances: Int = 0
    var hasInstanceData = false

    init(platformService: PlatformService) {
        self.platformService = platformService
    }

    func loadStats() async {
        await run(\.load) {
            let attempt = load.attempt
            let stats = try await platformService.getStats()
            // A newer load began meanwhile: these older numbers change nothing.
            guard load.attempt == attempt else { return Date() }
            // cpuCoresAvailable and ramAvailable are the cluster's capacity;
            // requested… is what is in use.
            cpu = stats.cores.flatMap { ResourceLoad(used: $0.requestedCPUCores, total: $0.cpuCoresAvailable) }
            ram = stats.ram.flatMap { ram in
                ram.ramAvailable.flatMap {
                    ResourceLoad(used: Self.parseRamGB(ram.requestedRAM ?? "0"), total: Self.parseRamGB($0))
                }
            }
            gpu = stats.gpu.flatMap { ResourceLoad(used: $0.used, total: $0.total) }

            totalInstances = stats.instances?.total ?? 0
            sessionInstances = stats.instances?.session ?? 0
            desktopAppInstances = stats.instances?.desktopApp ?? 0
            headlessInstances = stats.instances?.headless ?? 0
            hasInstanceData = stats.instances != nil

            return Date()
        }
    }

    /// Parses RAM strings like "16G", "512 Mi", "2T" to a Double in GB; 0 when it is none.
    nonisolated static func parseRamGB(_ ramString: String) -> Double {
        let s = ramString.trimmingCharacters(in: .whitespaces).lowercased()
        // Longest first, so "gb" is not read as "b".
        let units: [(suffix: String, gigabytes: Double)] = [
            ("gib", 1), ("gb", 1), ("gi", 1), ("g", 1),
            ("mib", 1 / 1024), ("mb", 1 / 1024), ("mi", 1 / 1024), ("m", 1 / 1024),
            ("tib", 1024), ("tb", 1024), ("ti", 1024), ("t", 1024),
            ("kib", 1 / 1_048_576), ("kb", 1 / 1_048_576), ("ki", 1 / 1_048_576), ("k", 1 / 1_048_576),
            ("b", 1 / 1_073_741_824),
        ]
        guard let unit = units.first(where: { s.hasSuffix($0.suffix) }) else { return Double(s) ?? 0 }
        let number = s.dropLast(unit.suffix.count).trimmingCharacters(in: .whitespaces)
        return (Double(number) ?? 0) * unit.gigabytes
    }
}
