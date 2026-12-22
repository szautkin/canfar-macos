// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os.log

/// Discovers Python installations. Discovery runs in background to avoid blocking UI.
@Observable
@MainActor
final class PythonDiscoveryService {
    static let shared = PythonDiscoveryService()

    private(set) var pythonPath: String?
    private(set) var isSearching = false
    private(set) var didSearch = false

    private var search: Task<Void, Never>?
    /// Counts resets, so a search begun before one writes nothing.
    private var generation = 0

    var isAvailable: Bool { pythonPath != nil }

    /// Trigger async discovery. Safe to call multiple times — only runs once.
    func discoverIfNeeded() {
        guard !didSearch, !isSearching else { return }
        isSearching = true
        let mine = generation
        search = Task {
            // Probing launches processes and waits for them: off the cooperative pool.
            let path = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: Self.findPython()) }
            }
            guard mine == generation else { return }
            pythonPath = path
            isSearching = false
            didSearch = true
            if let path {
                Self.logger.info("Found Python at \(path)")
            } else {
                Self.logger.warning("No working Python 3 found")
            }
        }
    }

    /// The interpreter to run, searching first when none is known.
    func resolvedPath() async -> String? {
        if let pythonPath, FileManager.default.isExecutableFile(atPath: pythonPath) { return pythonPath }
        // None, or gone since: it may have been installed meanwhile.
        if didSearch { reset() }
        discoverIfNeeded()
        await search?.value
        return pythonPath
    }

    func reset() {
        generation += 1
        search = nil
        isSearching = false
        pythonPath = nil
        didSearch = false
    }

    // MARK: - Static sync finder (called from background thread only)

    nonisolated static let logger = Logger(subsystem: "com.codebg.VerbinalPi", category: "PythonDiscovery")

    /// Path to the bundled python interpreter inside the app, if present.
    /// Shipping a bundled Python is required for sandboxed distribution, since
    /// sandbox forbids launching binaries outside the app container.
    nonisolated static var bundledPythonPath: String? {
        guard let url = Bundle.main.url(forResource: "python/bin/python3", withExtension: nil)
                     ?? Bundle.main.bundleURL
                        .appendingPathComponent("Contents/Resources/python/bin/python3")
                        .existingFile
        else { return nil }
        return url.path
    }

    /// The bundled Python ships without pip (App Store rule 2.5.2).
    nonisolated static func canInstallPackages(with path: String) -> Bool {
        guard path == bundledPythonPath else { return true }
        let lib = URL(fileURLWithPath: path).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("lib")
        let versions = (try? FileManager.default.contentsOfDirectory(atPath: lib.path)) ?? []
        return versions.contains {
            FileManager.default.fileExists(atPath: lib.appendingPathComponent("\($0)/site-packages/pip").path)
        }
    }

    /// Synchronous Python discovery — MUST be called off main thread.
    /// Preference order:
    ///   1. Bundled python (shipped inside the app — sandbox-safe).
    ///   2. User-installed pythons on the host (dev builds only; sandbox would block).
    nonisolated static func findPython() -> String? {
        if let bundled = bundledPythonPath, runsPython3(bundled) {
            logger.info("Using bundled Python at \(bundled, privacy: .public)")
            return bundled
        }

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "/opt/homebrew/bin/python3",
            "/opt/homebrew/bin/python3.14",
            "/opt/homebrew/bin/python3.13",
            "/opt/homebrew/bin/python3.12",
            "/opt/homebrew/bin/python3.11",
            "/usr/local/bin/python3",
            "/usr/local/bin/python3.14",
            "/usr/local/bin/python3.13",
            "/usr/local/bin/python3.12",
            "\(home)/miniconda3/bin/python3",
            "\(home)/anaconda3/bin/python3",
            "\(home)/miniforge3/bin/python3",
            "\(home)/mambaforge/bin/python3",
            "/Library/Frameworks/Python.framework/Versions/Current/bin/python3",
        ]
        for path in candidates {
            if runsPython3(path) {
                logger.info("Using host Python at \(path, privacy: .public) (bundled not available)")
                return path
            }
        }
        return nil
    }

    /// Whether `path` runs and says it is Python 3, within `timeout` seconds.
    nonisolated static func runsPython3(_ path: String, timeout: TimeInterval = 10) -> Bool {
        guard FileManager.default.isExecutableFile(atPath: path) else { return false }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = ["--version"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        var env = ProcessInfo.processInfo.environment
        env.removeValue(forKey: "APP_SANDBOX_CONTAINER_ID")
        proc.environment = env
        do {
            try proc.run()
        } catch {
            return false
        }
        // A stub waiting on a dialog or the network must not hold the search.
        let pid = proc.processIdentifier
        let giveUp = DispatchWorkItem { kill(pid, SIGKILL) }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: giveUp)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        giveUp.cancel()
        guard proc.terminationStatus == 0 else { return false }
        return String(data: data, encoding: .utf8)?.contains("Python 3") == true
    }
}

private extension URL {
    /// Returns self when the file at this URL exists, otherwise nil.
    /// Used by bundledPythonPath to probe Contents/Resources/python without
    /// depending on Bundle's flat resource-lookup semantics.
    var existingFile: URL? {
        FileManager.default.fileExists(atPath: path) ? self : nil
    }
}
