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

    init(fallbackTotal: Int64, onProgress: @escaping NetworkClient.TransferProgressHandler) {
        self.fallbackTotal = fallbackTotal
        self.onProgress = onProgress
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        let observation = task.progress.observe(
            \.completedUnitCount,
            options: [.new]
        ) { [weak self] progress, _ in
            guard let self else { return }
            let completed = progress.completedUnitCount
            let progressTotal = progress.totalUnitCount
            let expected =
                (progressTotal > 0 && progressTotal < Int64.max / 4)
                ? progressTotal
                : self.fallbackTotal
            self.report(transferred: completed, expected: expected)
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
        let total = expected > 0 ? expected : fallbackTotal
        onProgress(transferred, total > 0 ? max(total, transferred) : 0)
    }
}
