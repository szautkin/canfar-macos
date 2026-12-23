// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Per-request delegate for async `upload(for:fromFile:delegate:)`.
/// Upload still delivers `didSendBodyData` on many OS versions; KVO on
/// `task.progress` covers the cases where it does not.
final class TransferProgressTaskDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let fallbackTotal: Int64
    private let onProgress: NetworkClient.TransferProgressHandler
    private let lock = NSLock()
    private var progressObservation: NSKeyValueObservation?
    /// The most said to have gone. The task tells it twice, in bytes and as
    /// its share, and the share can lag: what was said is never taken back.
    private var most: Int64 = -1

    init(fallbackTotal: Int64, onProgress: @escaping NetworkClient.TransferProgressHandler) {
        self.fallbackTotal = fallbackTotal
        self.onProgress = onProgress
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        let observation = task.progress.observe(
            \.completedUnitCount,
            options: [.new]
        ) { [weak self] progress, _ in
            guard let self, self.fallbackTotal > 0 else { return }
            // The task counts in units of its own (100 for the whole, not
            // bytes): only its share of the file says how much has gone.
            let sent = Int64((progress.fractionCompleted * Double(self.fallbackTotal)).rounded())
            self.report(transferred: sent, expected: self.fallbackTotal)
        }
        lock.withLock { progressObservation = observation }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.withLock {
            progressObservation?.invalidate()
            progressObservation = nil
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        report(transferred: totalBytesSent, expected: totalBytesExpectedToSend)
    }

    private func report(transferred: Int64, expected: Int64) {
        let isMore = lock.withLock {
            guard transferred > most else { return false }
            most = transferred
            return true
        }
        guard isMore else { return }
        let total = expected > 0 ? expected : fallbackTotal
        onProgress(transferred, total > 0 ? max(total, transferred) : 0)
    }
}
