// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 96's oracle O6 (AppEventsOracleTests): read docs/oracles.md before changing it.

import Foundation
import VerbinalKit

/// Every event an assistant can be told of (plan 96's catalogue, tier 1: what the session log's hub
/// hears; tier 3: what the bridge alone tells, `EventCatalogue.bridge`; tier 4: the app's other
/// sources, `sources`). Data are ids, states, numbers and the app's own words (E5); names, messages and what a
/// service said stay with the tools that read them.
enum AppEventCatalogue {
    static let catalogue = EventCatalogue([
        EventType("request.finished",
                  "A request to a service — CADC's, CANFAR's or any other — got its answer, or failed. For diagnosing: "
                    + "many a minute while a sync, a search or a run goes; to wait for an end, hear that end's own event, "
                    + "or filter these (failedOnly, service).",
                  arguments: [service, startedBy, mine,
                              EventArgument("failedOnly", .onlyTrue("failed"), "true: only those that failed.")],
                  fields: [EventField("request", .integer, "The request's number in the session log."),
                           serviceField,
                           EventField("outcome", .word(RequestOutcome.allCases.map(\.rawValue)), "How it ended."),
                           EventField("failed", .boolean, "It failed (a cancel is not a failure)."),
                           EventField("status", .integer, "The HTTP status, when there was an answer.", required: false),
                           EventField("error", .integer, "The URLError code, when there was none.", required: false),
                           EventField("seconds", .number, "How long it took."),
                           startedByField, callField, proposalField, taskField,
                           EventField("tool", .id, "The Verbinal tool whose call it was made for, when one was: "
                                        + "a guide tool's is not named.", required: false),
                           EventField("taskKind", .word(TaskKind.allCases.map(\.rawValue)),
                                      "The kind of work of the activity bar's task it ran in, while that task runs.",
                                      required: false)]),
        EventType("service.failing", "A service has started failing.", arguments: [service],
                  fields: [serviceField,
                           EventField("request", .integer, "The failed request that tipped it."),
                           EventField("status", .integer, "Its HTTP status.", required: false),
                           EventField("error", .integer, "Its URLError code.", required: false)]),
        EventType("service.recovered", "A failing service answers again.", arguments: [service],
                  fields: [serviceField, EventField("request", .integer, "The request it answered.")]),
        activity("activity.started", "A line of the activity bar began."),
        activity("activity.paused", "A line of the activity bar was paused."),
        activity("activity.resumed", "A paused line of the activity bar was resumed."),
        activity("activity.finished", "A line of the activity bar ended: succeeded, failed, cancelled or refused; "
                    + "how long it took, and the requests made for it.",
                 more: [EventField("seconds", .number, "How long it ran."),
                        EventField("requests", .integer, "The requests made for it while it was on the bar."),
                        EventField("failedRequests", .integer, "Those that failed.")]),
        EventType("change.made", "A change was made: by the person in the app, an assistant, or the app.",
                  arguments: [EventArgument("kind", .equals("kind"), "Only changes of this kind: delete_session …"),
                              startedBy, mine],
                  fields: [EventField("change", .id, "The change's id."),
                           EventField("kind", .id, "Its kind, as a proposal names it: delete_session …"),
                           EventField("verb", .id, "What was done, in the past tense: deleted …"),
                           EventField("outcome", .word(Change.Outcome.allCases.map(\.rawValue)), "How it ended."),
                           EventField("seconds", .number, "How long it took."),
                           startedByField, callField, proposalField, taskField]),
        EventType("decision.made",
                  "The app decided by a rule: applied at once, held for the person, retried, stopped waiting, "
                    + "a sign-in kept or lost, a service moved.",
                  arguments: [EventArgument("rule", .equals("rule"), "Only decisions by this rule.",
                                            values: Decision.Rule.allCases.map(\.rawValue))],
                  fields: [EventField("rule", .word(Decision.Rule.allCases.map(\.rawValue)), "The rule."),
                           startedByField, callField, proposalField, taskField]),
        proposal("proposal.arrived", "A proposal arrived in Pending.",
                 more: [EventField("origin", .id, "Where it came from: user, or external/ and its client's fingerprint.")]),
        proposal("proposal.applied", "A proposal was applied.",
                 more: [EventField("appliedBy", .word(ApplyActor.allCases.map(\.rawValue)),
                                   "Who applied it: the person from Pending, autoApply as the call arrived, or background.")]),
        proposal("proposal.rejected", "The person rejected a proposal."),
        proposal("proposal.withdrawn", "A proposal was withdrawn."),
        proposal("proposal.failed", "Applying a proposal failed."),
        proposal("proposal.expired", "A proposal waited out its time unapplied."),
        EventType("hints.dismissed",
                  "The last hint of a set an assistant showed has gone (show_ui_hints, point_at_ui), and how: "
                    + "a tour can wait on the person's reading.",
                  arguments: [EventArgument("set", .equals("set"), "Only this hint set: as show_ui_hints answered it.")],
                  fields: [EventField("set", .id, "The hint set."),
                           EventField("how", .word(UIHintDismissal.allCases.map(\.rawValue)), "How its last hint went.")]),
        EventType("signin.changed", "The person's CADC sign-in changed: signed in or out, renewed, expired, or kept offline.",
                  fields: [EventField("state", .word(SigninState.allCases.map(\.rawValue)),
                                      "signedIn, signedOut, renewed (signed in again with the stored password), "
                                        + "expired (they must sign in), offline (kept, unchecked: CADC could not be reached).")]),
    ] + sources + EventCatalogue.bridge)

    enum SigninState: String, CaseIterable {
        case signedIn, signedOut, renewed, expired, offline
    }

    // MARK: Parts several types share

    static let mine = EventArgument("mine", .mine, "true (the default): only what this session's own calls caused; "
                                    + "false: everyone's.", byDefault: true)
    static let startedBy = EventArgument("startedBy", .equals("startedBy"), "Only those started by: person, assistant or app.",
                                         values: Initiator.allCases.map(\.rawValue))
    static let service = EventArgument("service", .equals("service"),
                                       "Only this service, by its id: cadc-tap, skaha, vospace … or another's host name.")

    static let serviceField = EventField("service", .id, "The service: CADC's and CANFAR's by id, any other by its host name.")
    static let startedByField = EventField("startedBy", .word(Initiator.allCases.map(\.rawValue)), "Who started it.")
    static let callField = EventField("call", .id, "The tool call that caused it, as the session log links it.", required: false)
    static let proposalField = EventField("proposal", .id, "The proposal it applied, or is about.", required: false)
    static let taskField = EventField("task", .integer, "The activity bar's task it ran in.", required: false)

    static func activity(_ name: String, _ description: String, more: [EventField] = []) -> EventType {
        EventType(name, description,
                  arguments: [EventArgument("kind", .equals("kind"), "Only this kind of work.",
                                            values: TaskKind.allCases.map(\.rawValue)),
                              EventArgument("task", .number("task"), "Only this line, by its number as list_activity gives it."),
                              mine],
                  fields: [EventField("task", .integer, "The task's number, as list_activity gives it."),
                           EventField("kind", .word(TaskKind.allCases.map(\.rawValue)), "The kind of work."),
                           EventField("progress", .word(TaskProgress.allCases.map(\.rawValue)), "Where it stands now."),
                           EventField("done", .integer, "How much is done, when its owner counts.", required: false),
                           EventField("total", .integer, "Out of how much, when known.", required: false),
                           EventField("by", .word(Initiator.allCases.map(\.rawValue)), "Who paused or resumed it.",
                                      required: false),
                           startedByField, callField, proposalField] + more)
    }

    static func proposal(_ name: String, _ description: String, more: [EventField] = []) -> EventType {
        EventType(name, description,
                  arguments: [EventArgument("kind", .equals("kind"), "Only proposals of this kind: delete_session …"), mine],
                  fields: [EventField("proposal", .id, "The proposal's id, as the call that made it answered."),
                           EventField("kind", .id, "Its kind: delete_session …")] + more)
    }
}
