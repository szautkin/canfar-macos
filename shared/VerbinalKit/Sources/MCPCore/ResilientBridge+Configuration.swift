// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

extension ResilientBridge {

    public struct Configuration: Sendable {
        /// What an assistant reads while the app cannot be reached.
        var closedMessage: String { whyClosed?() ?? notRunningMessage }

        public var serverName: String
        public var serverVersion: String
        /// The tool error and handshake instructions while the app is closed.
        public var notRunningMessage: String
        /// Why the app cannot be reached now, when the relay knows better
        /// than `notRunningMessage` (plan 36 2.5); nil keeps that.
        public var whyClosed: (@Sendable () -> String?)? = nil
        /// What the handshake tells an assistant besides that the app is
        /// closed — how to start once it is running.
        public var instructions: String?
        /// How often it looks for the app at first, and after `patience`.
        public var reconnectInterval: Duration
        public var patientReconnectInterval: Duration
        /// How long the app may be away before the relay looks less often (plan 52 A2).
        public var patience: Duration
        /// Who the relay is, told to the app with its introduction (plan 52 A6).
        public var identity: RelayIdentity?
        /// How long a replayed handshake may take (the app may ask the user
        /// to approve the assistant).
        public var handshakeTimeout: Duration
        /// How long the assistant's first messages wait for the first
        /// connection attempt. Past it they are answered as if the app were
        /// closed, and a late connection replays the handshake — an attempt
        /// stuck in the file system must not leave the handshake unanswered.
        public var firstConnectGrace: Duration
        /// The heartbeats a stream of events may ask for, and the one it gets unasked: the app's, which the
        /// bridge keeps while the app is away (plan 96 tier 3).
        public var eventHeartbeats: ClosedRange<Int>
        public var eventHeartbeat: Int

        public init(serverName: String, serverVersion: String, notRunningMessage: String, instructions: String? = nil,
                    whyClosed: (@Sendable () -> String?)? = nil, identity: RelayIdentity? = nil,
                    reconnectInterval: Duration = .seconds(2), patientReconnectInterval: Duration = .seconds(30),
                    patience: Duration = .seconds(60), handshakeTimeout: Duration = .seconds(120),
                    firstConnectGrace: Duration = .seconds(3), eventHeartbeats: ClosedRange<Int> = EventsWire.heartbeats,
                    eventHeartbeat: Int = EventsWire.defaultHeartbeat) {
            self.whyClosed = whyClosed
            self.serverName = serverName
            self.serverVersion = serverVersion
            self.notRunningMessage = notRunningMessage
            self.instructions = instructions
            self.identity = identity
            self.reconnectInterval = reconnectInterval
            self.patientReconnectInterval = patientReconnectInterval
            self.patience = patience
            self.handshakeTimeout = handshakeTimeout
            self.firstConnectGrace = firstConnectGrace
            self.eventHeartbeats = eventHeartbeats
            self.eventHeartbeat = eventHeartbeat
        }
    }
}
