// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// Shared display helpers for session status, type colors, icons, and time formatting.
enum SessionDisplay {

    // MARK: - Status Color

    static func statusColor(_ status: String) -> Color {
        switch status.lowercased() {
        case "running": return .green
        case "pending": return .orange
        case "failed", "error": return .red
        case "terminating": return .gray
        default: return .gray
        }
    }

    // MARK: - Status Localization

    /// Map a raw backend status string ("Running", "pending", "Failed", …) to
    /// a locale-aware display string routed through the catalog. Unknown
    /// statuses are returned as-is so we don't eat novel server states.
    static func localizedStatus(_ status: String) -> String {
        switch status.lowercased() {
        case "running":     return String(localized: "Running")
        case "pending":     return String(localized: "Pending")
        case "failed",
             "error":       return String(localized: "Failed")
        case "completed":   return String(localized: "Completed")
        case "succeeded":   return String(localized: "Succeeded")
        case "terminated",
             "terminating": return String(localized: "Terminated")
        case "stopped":     return String(localized: "Stopped")
        default:            return status
        }
    }

    /// A session's status as a person reads it: CANFAR lists an expired
    /// session as Failed until it is deleted, and it reads Expired (the
    /// person, 2026-11-21).
    static func localizedStatus(of session: Session, now: Date = Date()) -> String {
        session.isFailed && session.isExpired(now: now) ? String(localized: "Expired") : localizedStatus(session.status)
    }

    /// An expired session is grey, as one that ended: nothing went wrong in it.
    static func statusColor(of session: Session, now: Date = Date()) -> Color {
        session.isFailed && session.isExpired(now: now) ? .gray : statusColor(session.status)
    }

    // MARK: - Session Types

    /// How a session type looks and reads: one entry each, so none is
    /// given a name and left without the rest.
    private struct Look {
        var name: String?
        var color = Color.secondary
        var asset: String?
        var icon = "questionmark.square"
    }

    private static func look(_ type: String) -> Look {
        switch type.lowercased() {
        case "notebook":
            Look(name: String(localized: "Notebook"), color: .blue, asset: "session-notebook", icon: "book.pages")
        case "desktop":
            Look(name: String(localized: "Desktop"), color: .purple, asset: "session-desktop", icon: "desktopcomputer")
        case "carta":
            Look(name: "CARTA", color: .teal, asset: "session-carta", icon: "map")
        case "contributed":
            Look(name: String(localized: "sessionType.contributed", defaultValue: "Contributed"),
                 color: Color(.systemOrange), asset: "session-contributed", icon: "shared.with.you")
        case "firefly":
            Look(name: "Firefly", color: .orange, asset: "session-firefly", icon: "flame")
        case "headless":
            // The Batch Jobs card's own symbol.
            Look(name: String(localized: "Headless"), icon: "gearshape.2")
        default:
            Look()
        }
    }

    static func typeColor(_ type: String) -> Color { look(type).color }

    /// A session type as the person reads it — "Calepin" in French, not the
    /// platform's "notebook" (QA 83, 83-H-1); an unknown one as it is.
    static func typeName(_ type: String) -> String { look(type).name ?? type }

    static func typeImageAsset(_ type: String) -> String? { look(type).asset }

    static func typeIcon(_ type: String) -> String { look(type).icon }

    // MARK: - Time Formatting

    static func formatTime(_ isoString: String) -> String {
        SharedFormatters.isoDate(isoString).map(displayFormatter.string(from:)) ?? isoString
    }

    // MARK: - Short Image Label

    static func shortImageLabel(_ image: String) -> String {
        ImageParser.shortLabel(image)
    }

    // MARK: - Resources

    /// A session card's resources. A fixed session shows what it was given;
    /// a flexible one has no sizes of its own — the platform sends none — so
    /// it shows what it uses now. CPU and RAM always; GPU only for a session
    /// that has one.
    struct Resources: Equatable {
        let cpu: String
        let ram: String
        let gpu: String?
        /// Usage, not a size: a flexible session.
        let inUse: Bool
    }

    static func resources(of session: Session) -> Resources {
        let flexible = !session.isFixedResources
        let gpus = Double(session.gpuAllocated.trimmingCharacters(in: .whitespaces)).flatMap { $0.isFinite ? $0 : nil } ?? 0
        return Resources(
            cpu: cores(flexible ? session.cpuUsage : session.cpuAllocated),
            ram: gigabytes(flexible ? session.memoryUsage : session.memoryAllocated, digits: flexible ? 2 : 0),
            gpu: gpus > 0 ? cores(session.gpuAllocated) : nil,
            inUse: flexible)
    }

    /// "1", "1.53", "<0.01"; "—" when the platform says nothing.
    static func cores(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard let value = Double(trimmed) else { return trimmed.isEmpty ? "—" : trimmed }
        // "nan" and "inf" read as numbers, and say nothing.
        guard value.isFinite else { return "—" }
        if value > 0, value < 0.01 { return "<0.01" }
        return value.formatted(.number.precision(.fractionLength(0...2)))
    }

    /// RAM as the launch form counts it — "2 GB" for the "2.15" the platform
    /// gives back for 2 asked (PlatformMemory.gigabytes reads it); "—" when it
    /// says nothing.
    static func gigabytes(_ raw: String, digits: Int) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard let value = PlatformMemory.gigabytes(trimmed) else { return trimmed.isEmpty ? "—" : trimmed }
        if value > 0, value < 0.01 { return String(localized: "<0.01 GB") }
        return String(localized: "\(value.formatted(.number.precision(.fractionLength(0...digits)))) GB")
    }

    // MARK: - Logs / Events Result Display

    /// Converts a logs/events fetch `Result` into text for the events/logs sheet.
    ///
    /// - A `.failure` is rendered as a distinct, user-visible error message so a
    ///   real fetch failure (auth/network/missing endpoint) is no longer
    ///   indistinguishable from "no data yet".
    /// - A `.success` with empty/whitespace content falls back to `emptyFallback`,
    ///   preserving the existing "no events/logs" rendering for genuinely empty
    ///   but successful fetches.
    /// - A `.success` with content passes it through unchanged.
    static func logResultText(_ result: Result<String, Error>, emptyFallback: String) -> String {
        switch result {
        case .success(let content):
            return content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? emptyFallback
                : content
        case .failure(let error):
            return String(format: String(localized: "Failed to load: %@"),
                          error.localizedDescription)
        }
    }

    /// The Mac's language and order: "MMM d, HH:mm" put French words in
    /// English order, "nov. 21, 21:15" (QA 83).
    private static let displayFormatter = SharedFormatters.monthDayShortTime
}
