// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

extension Task where Failure == any Error {
    /// The task's value, or `CancellationError` as soon as the caller is
    /// cancelled; the task goes on. For one that several callers share: plain
    /// `value` keeps a cancelled caller, and its deadline, waiting to the end.
    var valueUnlessCancelled: Success {
        get async throws {
            let (results, continuation) = AsyncStream<Result<Success, any Error>>.makeStream()
            Task<Void, Never> {
                continuation.yield(await self.result)
                continuation.finish()
            }
            for await result in results { return try result.get() }
            throw _Concurrency.CancellationError()
        }
    }
}
