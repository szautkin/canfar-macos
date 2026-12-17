// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 96's oracle O6 (AppSourcesOracleTests): read docs/oracles.md before changing it.

import Foundation
import VerbinalKit

/// The events of the app's other sources (plan 96 tier 4): what `AppHappening` tells. A status the
/// platform gave is told only as one of the words listed here; any other is `unknown` (E5).
extension AppEventCatalogue {
    static let sources: [EventType] = [
        EventType("session.status_changed",
                  "A CANFAR session's status changed, as Verbinal read the platform's list: it appeared, moved "
                    + "(pending → running …), or is gone from it. Read while the Portal's list is kept up to date.",
                  arguments: [EventArgument("session", .equals("session"), "Only this session, by its id."),
                              EventArgument("type", .equals("type"), "Only sessions of this type.", values: sessionTypes),
                              settledOnly],
                  fields: [EventField("session", .id, "The session's id, as list_sessions gives it."),
                           EventField("type", .word(sessionTypes), "Its type."),
                           fromField, toField, settledField]),
        EventType("job.status_changed",
                  "A batch job's status changed, as Verbinal read the platform's list: it appeared, moved, or is gone.",
                  arguments: [EventArgument("job", .equals("job"), "Only this job, by its id."), settledOnly],
                  fields: [EventField("job", .id, "The job's id, as list_headless_jobs gives it."),
                           fromField, toField, settledField]),
        EventType("jobs.ended",
                  "More batch jobs ended at once than Verbinal notifies by name: the one notification it sent.",
                  fields: [EventField("completed", .integer, "How many completed."),
                           EventField("failed", .integer, "How many failed.")]),
        EventType("compute.state_changed", "Remote Compute's session moved, as get_compute_state says it.",
                  fields: [EventField("from", .word(computeStates), "Where it stood."),
                           EventField("to", .word(computeStates), "Where it stands now.")]),
        EventType("compute.run_finished",
                  "Code sent to Remote Compute (run_code, or the person's Run) finished, or Verbinal stopped waiting for it.",
                  arguments: [EventArgument("execution", .equals("execution"), "Only this run, by the id run_code answered.")],
                  fields: [EventField("execution", .id, "The run's id."),
                           EventField("status", .word(runStatuses),
                                      "ok, error or timeout, as the session's runner said; noResult or notSent, Verbinal's."),
                           EventField("ok", .boolean, "It ran and ended well."),
                           EventField("exitCode", .integer, "The code's exit code, when the runner gave one.", required: false)]),
        EventType("search.finished", "A search of CADC's archive ended: the Search form's, or ADQL's.",
                  arguments: [mine],
                  fields: [EventField("search", .integer, "The search's number since Verbinal started."),
                           EventField("tab", .word(AppHappening.SearchTab.allCases.map(\.rawValue)), "Where it was asked."),
                           EventField("outcome", .word(AppHappening.SearchEnd.allCases.map(\.rawValue)),
                                      "completed, failed, cancelled, or refused: not sent, as the query could not run."),
                           EventField("rows", .integer, "The rows it found, when it completed.", required: false)]),
        EventType("sync.finished",
                  "A round of the storage sync ended (Settings ▸ Storage): what it moved, and what waits for the person.",
                  fields: [EventField("imported", .integer, "Items brought to this Mac."),
                           EventField("sent", .integer, "Items sent to storage."),
                           EventField("failed", .boolean, "It failed; Verbinal tries again by itself."),
                           EventField("found", .integer, "Conflicts it found."),
                           EventField("toChoose", .integer, "Conflicts waiting for the person in all."),
                           EventField("seconds", .number, "How long the round took."),
                           EventField("task", .integer, "Its line on the activity bar, as list_activity gives it: a round "
                                        + "that failed or found conflicts has one, and so does a long one.",
                                      required: false)]),
        EventType("sync.conflict",
                  "Conflicts of the storage sync began waiting for the person in a collection: list_sync_conflicts reads them.",
                  arguments: [EventArgument("collection", .equals("collection"), "Only this collection, by its id.")],
                  fields: [EventField("collection", .id, "The collection, as list_sync_conflicts names it."),
                           EventField("new", .integer, "How many began waiting."),
                           EventField("waiting", .integer, "How many wait in it now.")]),
        EventType("screen.changed", "The window went to another screen, by the person or navigate_to.",
                  fields: [EventField("mode", .word(AppMode.allCases.map(\.rawValue)), "The screen, as navigate_to names it.")]),
        EventType("window.changed",
                  "Verbinal's windows came into the person's sight, or went out of it: hidden (⌘H), minimized, on "
                    + "another desktop, closed, or shown again. While none shows, list_ui_targets, hints and open_ui "
                    + "wait for the person to bring one back: this says when.",
                  fields: [EventField("state", .word(AppHappening.WindowState.allCases.map(\.rawValue)),
                                      "Where they are: shown, hidden, elsewhere (another desktop), minimized or closed.")]),
        EventType("viewer.opened", "A tab opened in the FITS or Cube Viewer: list_open_tabs says what it shows.",
                  fields: [viewerField, tabField, EventField("index", .integer, "Its place among the viewer's tabs, from 0.")]),
        EventType("viewer.closed", "A tab of the FITS or Cube Viewer closed.", fields: [viewerField, tabField]),
        EventType("settings.changed",
                  "The person changed what assistants may do (Settings ▸ AI Agent), or Remote Compute's image (Settings ▸ AI Compute).",
                  fields: [EventField("section", .word(AppHappening.SettingsSection.allCases.map(\.rawValue)),
                                      "aiAgent: get_current_view.permissions reads it; aiCompute: get_compute_config.")]),
        EventType("network.changed", "The Mac went offline, came back, or moved to another network.",
                  fields: [EventField("connectivity", .word(["online", "offline", "unknown"]), "Whether it is online."),
                           EventField("interface", .word(interfaces), "The network it uses.")]),
        EventType("export.finished", "A research bundle was written (Export).",
                  fields: [EventField("bundle", .id, "Its folder's name, which Verbinal gives it."),
                           EventField("modules", .integer, "How many of Verbinal's parts it holds.")]),
        EventType("agentSession.ending",
                  "This session ends soon without a call: any call keeps it. Told only to the session it is about; "
                    + "listening to events is not a call.",
                  ownOnly: true,
                  fields: [EventField("secondsLeft", .integer, "Seconds until it ends.")]),
    ]

    // MARK: Words

    /// The platform's statuses as told; any other is `unknown`, and `gone` is no longer listed.
    static let platformStatuses = ["pending", "running", "terminating", "succeeded", "completed", "failed", "error"]
    static let statusWords = platformStatuses + ["unknown", "gone"]
    /// Statuses a session or job settles in: no longer on its way.
    static let settledStatuses: Set<String> = ["running", "succeeded", "completed", "failed", "error", "gone"]
    static let sessionTypes = ["notebook", "desktop", "carta", "contributed", "firefly", "headless", "desktop-app", "other"]
    static let computeStates = ["notSetUp", "stopped", "starting", "notReady", "running", "stopping", "failed"]
    static let runStatuses = ["ok", "error", "timeout", ComputeRun.noResult, ComputeRun.notSent]
    static let interfaces = ["wifi", "wired", "cellular", "loopback", "other"]

    /// A word of `words` for what a service said, or `fallback`.
    static func word(_ said: String?, of words: [String], else fallback: String) -> String {
        let lowered = said?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        return words.first { $0.lowercased() == lowered } ?? fallback
    }

    // MARK: Parts several types share

    static let settledOnly = EventArgument("settledOnly", .onlyTrue("settled"),
                                           "true: only when it settles: running, ended, or gone.")
    static let fromField = EventField("from", .word(statusWords), "Its status before; absent when it just appeared.",
                                      required: false)
    static let toField = EventField("to", .word(statusWords), "Its status now; gone when no longer listed.")
    static let settledField = EventField("settled", .boolean, "It is no longer on its way: running, ended, or gone.")
    static let viewerField = EventField("viewer", .word(AppHappening.Viewer.allCases.map(\.rawValue)), "The viewer.")
    static let tabField = EventField("tab", .id, "The tab's id, for as long as it is open.")
}
