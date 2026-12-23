// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os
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
    private static let exportGroupID = "com.codebg.Verbinal.export"
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "Notifications")

    static func requestPermissionIfNeeded() {
        guard delivers else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            if settings.authorizationStatus == .notDetermined {
                center.requestAuthorization(options: [.alert, .sound, .badge]) { _, error in
                    if let error { logger.error("Notification permission: \(error.localizedDescription, privacy: .public)") }
                }
            }
        }
    }

    static func sendJobCompleted(id: String, sessionName: String, image: String) {
        sent.notify(.jobCompleted(job: id))
        post("completed-\(id)", title: String(localized: "Batch Job Completed"),
             body: String(localized: "\(sessionName) finished successfully"),
             subtitle: shortImageLabel(image), group: groupID)
    }

    static func sendJobFailed(id: String, sessionName: String, image: String) {
        sent.notify(.jobFailed(job: id))
        post("failed-\(id)", title: String(localized: "Batch Job Failed"),
             body: String(localized: "\(sessionName) has failed"),
             subtitle: shortImageLabel(image), group: groupID, timeSensitive: true)
    }

    /// Many jobs ended at once — one notification for them all: "12 done ·
    /// 3 failed".
    static func sendJobsEnded(completed: Int, failed: Int, summary: String) {
        sent.notify(.jobsEnded(completed: completed, failed: failed))
        post("jobs-ended", title: String(localized: "Batch Jobs Ended"), body: summary,
             group: groupID, timeSensitive: failed > 0)
    }

    /// A pending session came up — the notification the person launching
    /// it is usually waiting for.
    static func sendSessionReady(id: String, sessionName: String, image: String) {
        sent.notify(.sessionReady(session: id))
        post("session-ready-\(id)", title: String(localized: "Session Ready"),
             body: String(localized: "\(sessionName) is running"),
             subtitle: shortImageLabel(image), group: sessionGroupID)
    }

    static func sendSessionFailed(id: String, sessionName: String, image: String) {
        sent.notify(.sessionFailed(session: id))
        post("session-failed-\(id)", title: String(localized: "Session Failed"),
             body: String(localized: "\(sessionName) failed to start"),
             subtitle: shortImageLabel(image), group: sessionGroupID, timeSensitive: true)
    }

    static func sendExportCompleted(bundleName: String, moduleSummary: String) {
        sent.notify(.exportCompleted(bundle: bundleName))
        post("export", title: String(localized: "Export Complete"), body: moduleSummary,
             subtitle: bundleName, group: exportGroupID)
    }

    // MARK: - Private

    /// A test run never shows the person a notification: `sent` hears it all the same.
    private static let delivers = !AppSupport.isTestHost

    /// `name` and the time make the request's identifier: a later one never replaces it.
    private static func post(_ name: String, title: String, body: String, subtitle: String = "",
                             group: String, timeSensitive: Bool = false) {
        guard delivers else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.subtitle = subtitle
        content.sound = .default
        content.threadIdentifier = group
        if timeSensitive { content.interruptionLevel = .timeSensitive }

        let request = UNNotificationRequest(identifier: "\(name)-\(Date().timeIntervalSince1970)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if let error { logger.error("Notification not posted: \(error.localizedDescription, privacy: .public)") }
        }
    }

    /// The image as a notification's subtitle names it.
    static func shortImageLabel(_ image: String) -> String {
        ImageParser.shortLabel(image)
    }
}
