// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os
import UserNotifications

/// The session-expiry reminders, on the person's word (plan 47 1.4): off
/// until they turn them on, which is when iOS asks for permission.
@Observable
@MainActor
final class ExpiryReminderScheduler {
    static let enabledKey = "ios.reminders.sessionExpiry"

    private let center: UNUserNotificationCenter
    private let defaults: UserDefaults
    /// On, and allowed by iOS.
    private(set) var isEnabled: Bool
    /// iOS refused, or the person turned notifications off in Settings.
    private(set) var isDenied = false
    /// The switch is being turned: iOS may be asking the person.
    private(set) var isChanging = false
    /// The last change asked for: each waits for the one before, so none is
    /// undone by an older one that finishes later.
    @ObservationIgnored private var last: Task<Void, Never>?

    init(center: UNUserNotificationCenter = .current(), defaults: UserDefaults = .standard) {
        self.center = center
        self.defaults = defaults
        self.isEnabled = defaults.bool(forKey: Self.enabledKey)
    }

    /// Turns the reminders on (asking iOS the first time) or off. Off
    /// removes every reminder waiting.
    func setEnabled(_ on: Bool, sessions: [PortalAttention.SessionFacts]) async {
        isChanging = true
        defer { isChanging = false }
        if !on {
            // Said at once, so a plan under way adds no more.
            isEnabled = false
            defaults.set(false, forKey: Self.enabledKey)
        }
        await inTurn { [self] in
            guard on else { return await removeAll() }
            let allowed = await requestPermission()
            isDenied = !allowed
            isEnabled = allowed
            defaults.set(allowed, forKey: Self.enabledKey)
            if allowed { await plan(sessions, now: Date()) }
        }
    }

    /// The reminders for these sessions, and no others: called after every
    /// load, renew and delete, and when the menu opens.
    func reschedule(_ sessions: [PortalAttention.SessionFacts], now: Date = Date()) async {
        await inTurn { [self] in
            await readAuthorization()
            await plan(sessions, now: now)
        }
    }

    private func inTurn(_ work: @escaping @MainActor () async -> Void) async {
        let previous = last
        let task = Task {
            await previous?.value
            await work()
        }
        last = task
        await task.value
    }

    /// Notifications are turned off, and on again, in Settings, behind Verbinal.
    private func readAuthorization() async {
        let status = await center.notificationSettings().authorizationStatus
        isDenied = status == .denied
        isEnabled = defaults.bool(forKey: Self.enabledKey)
            && [.authorized, .provisional, .ephemeral].contains(status)
    }

    private func plan(_ sessions: [PortalAttention.SessionFacts], now: Date) async {
        guard isEnabled else { return }
        await removeAll()
        for reminder in ExpiryReminderPlan.reminders(for: sessions, now: now) {
            guard isEnabled else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "\(reminder.sessionName) expires in \(Int(ExpiryReminderPlan.lead / 60)) minutes")
            content.body = String(localized: "Renew it in Verbinal, or save your work.")
            content.sound = .default
            // A span, not wall-clock parts: it holds across time zones and
            // the change of the clocks.
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, reminder.fireAt.timeIntervalSinceNow), repeats: false)
            do {
                try await center.add(UNNotificationRequest(identifier: reminder.identifier, content: content, trigger: trigger))
            } catch {
                Self.log.error("A session reminder was not scheduled: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private static let log = Logger(subsystem: "com.codebg.Verbinal", category: "Reminders")

    private func removeAll() async {
        let ours = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(ExpiryReminderPlan.identifierPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: ours)
    }

    private func requestPermission() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        default:
            do {
                return try await center.requestAuthorization(options: [.alert, .sound])
            } catch {
                Self.log.error("Notifications were not asked for: \(error.localizedDescription, privacy: .public)")
                return false
            }
        }
    }
}

/// Shows Verbinal's notifications while it is in front too: iOS keeps them
/// out of sight otherwise.
final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationPresenter()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
