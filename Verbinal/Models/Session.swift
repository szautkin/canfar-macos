// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

// Raw API response — matches Skaha JSON exactly
struct SkahaSessionResponse: Codable {
    let id: String
    let userid: String?
    let runAsUID: String?
    let runAsGID: String?
    let supplementalGroups: [Int]?
    let image: String
    let type: String
    let status: String
    let name: String
    // CANFAR leaves these out while a session is pending.
    let startTime: String?
    let expiryTime: String?
    let connectURL: String?
    let requestedRAM: String?
    let requestedCPUCores: String?
    let requestedGPUCores: String?
    let ramInUse: String?
    let cpuCoresInUse: String?
    let isFixedResources: Bool?
}

// Normalized app-internal model
struct Session: Identifiable, Equatable {
    let id: String
    var sessionType: String
    var sessionName: String
    var status: String
    var containerImage: String
    var startedTime: String
    var expiresTime: String
    var connectUrl: String
    var memoryUsage: String
    var memoryAllocated: String
    var cpuUsage: String
    var cpuAllocated: String
    var gpuAllocated: String
    var isFixedResources: Bool

    /// What it was given, as a person reads it: a flexible session has no
    /// fixed cores or RAM, and says so rather than nothing (QA L8).
    var coresGiven: String { cpuAllocated.isEmpty && !isFixedResources ? "flexible" : cpuAllocated }
    var ramGiven: String { memoryAllocated.isEmpty && !isFixedResources ? "flexible" : memoryAllocated }

    private var statusLower: String { SessionLife.normalized(status) }
    var isPending: Bool { statusLower == "pending" || statusLower == "terminating" }
    var isRunning: Bool { statusLower == "running" }
    var isFailed: Bool { statusLower == "failed" || statusLower == "error" }
    /// Ended — failed, expired, completed: it holds no work (`SessionLife`).
    var hasEnded: Bool { SessionLife.hasEnded(status) }
    /// Past its expiry time: CANFAR ended it then.
    func isExpired(now: Date = Date()) -> Bool { SessionLife.isExpired(expiresTime, now: now) }

    init(from raw: SkahaSessionResponse) {
        self.id = raw.id
        self.sessionType = raw.type
        self.sessionName = raw.name
        self.status = raw.status
        self.containerImage = raw.image
        self.startedTime = raw.startTime ?? ""
        self.expiresTime = raw.expiryTime ?? ""
        self.connectUrl = raw.connectURL ?? ""
        self.memoryAllocated = raw.requestedRAM ?? ""
        self.memoryUsage = raw.ramInUse ?? ""
        self.cpuAllocated = raw.requestedCPUCores ?? ""
        self.cpuUsage = raw.cpuCoresInUse ?? ""
        self.gpuAllocated = raw.requestedGPUCores ?? ""
        self.isFixedResources = raw.isFixedResources ?? true
    }
}

/// What a session's status and expiry say of it. CANFAR ends a session at its
/// expiry time and lists it as Failed until someone deletes it: it holds no
/// work, so deleting it stops nothing, and needs no permission (the person,
/// 2026-11-21). The expired `verbinal-compute` session of 17 November sat
/// Failed, and Stop did not remove it (QA 79 X2).
enum SessionLife {
    /// Ended: failed, completed, succeeded or terminated. Pending, Running and
    /// Terminating are not: they hold, or are letting go of, work.
    static func hasEnded(_ status: String) -> Bool {
        ["failed", "error", "completed", "succeeded", "terminated"].contains(normalized(status))
    }

    /// A status as it is compared: CANFAR's word, however it is cased or padded.
    static func normalized(_ status: String) -> String {
        status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Its expiry time, as CANFAR writes it (ISO 8601, with or without a fraction).
    static func expiry(_ text: String) -> Date? {
        SharedFormatters.isoDate(text.trimmingCharacters(in: .whitespaces))
    }

    static func isExpired(_ expiresTime: String, now: Date = Date()) -> Bool {
        expiry(expiresTime).map { $0 <= now } ?? false
    }

    /// What an assistant is told of an ended session; nil for a live one.
    static func note(status: String, expiresTime: String, now: Date = Date()) -> String? {
        guard hasEnded(status) else { return nil }
        let clears = "delete_session removes it, and needs no permission: it holds no work"
        if isExpired(expiresTime, now: now) {
            return "Expired at \(expiresTime): CANFAR ends a session at its expiry, and lists it as \(status) until it is deleted. \(clears)."
        }
        if ["failed", "error"].contains(normalized(status)) {
            return "It failed: get_session_events says why. \(clears)."
        }
        return "It has ended. \(clears)."
    }
}

enum SessionTypeNames {
    /// The sessions a person opens.
    static let interactive = ["notebook", "desktop", "firefly", "carta", "contributed"]
    /// Those, and batch jobs' images.
    static let withHeadless = interactive + ["headless"]
    /// As a tool's schema lists them.
    static func schemaList(_ types: [String]) -> String { types.map { "\"\($0)\"" }.joined(separator: ", ") }
}

/// A session's name, checked before a launch is asked for. CANFAR answered a
/// 100-character name with an HTTP 500 that did not say why (QA 79, 79-K-3):
/// it keeps the name as a Kubernetes label, which holds 63 characters.
enum SessionNameRule {
    static let maxLength = 63

    /// Why CANFAR cannot take `name`, in English for an assistant; nil when it can.
    static func problem(_ name: String) -> String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "A session's name cannot be blank." }
        return name.count > maxLength
            ? "A session's name is at most \(maxLength) characters; this one has \(name.count). CANFAR fails to start a session with a longer one."
            : nil
    }
}
