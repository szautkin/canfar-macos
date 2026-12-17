// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
// `UserNotifications` predates Sendable annotations; the compiler
// can't prove `UNUserNotificationCenter` is safe to capture in the
// callback closures here even though it is. `@preconcurrency`
// silences the resulting warnings without adding runtime work.
@preconcurrency import UserNotifications
import VerbinalKit

enum NotificationService {
    /// What a notification was about, by id: each has an event an assistant can be told (plan 96 E4).
    enum Notice: Equatable, Sendable {
        case jobCompleted(job: String)
        case jobFailed(job: String)
        case jobsEnded(completed: Int, failed: Int)
        case sessionReady(session: String)
        case sessionFailed(session: String)
        case exportCompleted(bundle: String)
    }

    /// Every notification, as it is sent: what the person is told, for the law that an assistant can
    /// be told it too.
    static let sent = Observers<Notice>()

    private static let groupID = "com.codebg.Verbinal.headless"
    private static let sessionGroupID = "com.codebg.Verbinal.sessions"

    static func requestPermissionIfNeeded() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            if settings.authorizationStatus == .notDetermined {
                center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
            }
        }
    }

    static func sendJobCompleted(id: String, sessionName: String, image: String) {
        sent.notify(.jobCompleted(job: id))
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Batch Job Completed")
        content.body = String(localized: "\(sessionName) finished successfully")
        content.subtitle = shortImageLabel(image)
        content.sound = .default
        content.threadIdentifier = groupID

        send(id: "completed-\(sessionName)-\(Date().timeIntervalSince1970)", content: content)
    }

    static func sendJobFailed(id: String, sessionName: String, image: String) {
        sent.notify(.jobFailed(job: id))
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Batch Job Failed")
        content.body = String(localized: "\(sessionName) has failed")
        content.subtitle = shortImageLabel(image)
        content.sound = .default
        content.threadIdentifier = groupID
        content.interruptionLevel = .timeSensitive

        send(id: "failed-\(sessionName)-\(Date().timeIntervalSince1970)", content: content)
    }

    /// Many jobs ended at once — one notification for them all: "12 done ·
    /// 3 failed".
    static func sendJobsEnded(completed: Int, failed: Int, summary: String) {
        sent.notify(.jobsEnded(completed: completed, failed: failed))
        let anyFailed = failed > 0
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Batch Jobs Ended")
        content.body = summary
        content.sound = .default
        content.threadIdentifier = groupID
        if anyFailed { content.interruptionLevel = .timeSensitive }

        send(id: "jobs-ended-\(Date().timeIntervalSince1970)", content: content)
    }

    /// A pending session came up — the notification the person launching
    /// it is usually waiting for.
    static func sendSessionReady(id: String, sessionName: String, image: String) {
        sent.notify(.sessionReady(session: id))
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Session Ready")
        content.body = String(localized: "\(sessionName) is running")
        content.subtitle = shortImageLabel(image)
        content.sound = .default
        content.threadIdentifier = sessionGroupID

        send(id: "session-ready-\(sessionName)-\(Date().timeIntervalSince1970)", content: content)
    }

    static func sendSessionFailed(id: String, sessionName: String, image: String) {
        sent.notify(.sessionFailed(session: id))
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Session Failed")
        content.body = String(localized: "\(sessionName) failed to start")
        content.subtitle = shortImageLabel(image)
        content.sound = .default
        content.threadIdentifier = sessionGroupID
        content.interruptionLevel = .timeSensitive

        send(id: "session-failed-\(sessionName)-\(Date().timeIntervalSince1970)", content: content)
    }

    static func sendExportCompleted(bundleName: String, moduleSummary: String) {
        sent.notify(.exportCompleted(bundle: bundleName))
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Export Complete")
        content.body = moduleSummary
        content.subtitle = bundleName
        content.sound = .default
        content.threadIdentifier = "com.codebg.Verbinal.export"

        send(id: "export-\(Date().timeIntervalSince1970)", content: content)
    }

    // MARK: - Private

    /// A test run never shows the person a notification: `sent` hears it all the same.
    private static let delivers = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil

    private static func send(id: String, content: UNNotificationContent) {
        guard delivers else { return }
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// Extracts a short label from a container image URL (e.g. "astroml:latest" from "images.canfar.net/skaha/astroml:latest").
    ///
    /// Keeps empty subsequences so a trailing-slash input (".../skaha/") yields an empty
    /// last segment, which falls back to the original string rather than silently
    /// surfacing the parent path segment.
    static func shortImageLabel(_ image: String) -> String {
        let parts = image.split(separator: "/", omittingEmptySubsequences: false)
        guard let last = parts.last, !last.isEmpty else { return image }
        return String(last)
    }
}
