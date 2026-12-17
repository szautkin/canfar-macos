// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import os

/// The streams of events a session listens to now, as Connected Assistants shows them (plan 96 D4):
/// told each time one opens or ends.
public struct OpenStreams: Sendable, Equatable {
    public struct Stream: Sendable, Equatable, Identifiable {
        /// The request that opened it, which the client cancels it by.
        public let id: JSONRPCID
        /// The one event it listens to.
        public let name: String
        public let since: Date

        public init(id: JSONRPCID, name: String, since: Date) {
            self.id = id
            self.name = name
            self.since = since
        }
    }

    /// Rises with each list told, from every connection: a list that arrives after a later one is
    /// stale, and is dropped.
    public let order: Int
    /// The oldest first.
    public let streams: [Stream]

    public init(_ streams: [Stream], order: Int = OpenStreams.next()) {
        self.streams = streams
        self.order = order
    }

    private static let told = OSAllocatedUnfairLock(initialState: 0)

    /// The next list's order.
    public static func next() -> Int {
        told.withLock { count in
            count += 1
            return count
        }
    }
}
