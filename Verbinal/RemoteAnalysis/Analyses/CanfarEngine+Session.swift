// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os
import VerbinalKit

/// The CANFAR engine's way to the session — a request in a folder, a stub
/// through Remote Compute, the answer read back — and the environment check
/// on its own (plan 55 2.4: Verify now, `verify_compute_env`).
extension CanfarEngine {
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "CanfarEngine")

    /// The check on its own, its failure said as a screen says it.
    func verified() async -> Result<ComputeEnvReport, any Error> {
        do { return .success(try await verify()) } catch let failure as AnalysisFailure {
            return .failure(Problem(.other, failure.english, retry: failure.code != "signedOut"))
        } catch {
            return .failure(error)
        }
    }

    /// What the package answered: its JSON, from the output or, when the
    /// output was cut short, from the result file; its log; the run.
    struct Answer {
        let data: Data?
        let log: String?
        let run: ComputeRun
    }

    /// The package's folder in the person's home, as the stub names it.
    var packageFolder: String { "\(AnalysisPackage.home)/\(deployer?.version ?? "")" }

    /// Sends the stub for `request` (from the person's home) and waits for
    /// its answer, read from the output or from `result`.
    func ask(id: String, request: String, result: String, purpose: ComputeRun.Purpose, timeout: Int) async throws -> Answer {
        let code = AnalysisRunRequest.stub(package: packageFolder, request: request)
        do {
            try await compute.submit(.init(id: id, language: "python", code: code, timeout_seconds: timeout),
                                     by: Initiator.current == .assistant ? .agent : .user, purpose: purpose, waitedOn: true)
        } catch RemoteComputeError.noRunner {
            // Not sent: the session's runner went quiet since it was last looked at (plan 62).
            throw AnalysisFailure.blocked(.noRunner(image: ComputeImageHistory.shortName(await compute.imageForNextRun())))
        }
        let run = try await finished(id)
        let file: RunCodeContract.ResultFile?
        if case .done(let done) = try await compute.fetchOut(id) { file = done } else { file = nil }
        var data = Self.lastLine(file?.decodedStdout, truncated: file?.truncated == true)
        let user = username()
        // A last line that is not the answer — a library's warning — leaves it in the result file.
        if !Self.isObject(data), !user.isEmpty {
            data = try await files.readFile(username: user, path: result, maxBytes: RunCodeContract.maxResultBytes) ?? data
        }
        return Answer(data: data, log: file?.decodedStderr.map(Self.tail), run: run)
    }

    private static func isObject(_ data: Data?) -> Bool {
        data.flatMap { try? JSONSerialization.jsonObject(with: $0) } is [String: Any]
    }

    /// Why an answer has nothing in it.
    static func silence(of answer: Answer) -> AnalysisFailure {
        switch answer.run.state {
        case "timeout":
            return .failed(code: "timeout", text: "It took longer than its \(answer.run.timeoutSeconds) s on the session.", details: answer.log)
        case ComputeRun.noResult:
            return .failed(code: "noResult", text: "No result came back from the compute session.", details: answer.log)
        default:
            return .failed(code: "noEnvelope", text: "The compute session answered without a result.", details: answer.log)
        }
    }

    /// Sends an analysis's stub and reads its envelope, with the image its run says it went to.
    func submit(_ call: AnalysisCall, _ folder: AnalysisRunFolder,
                attempt: Int) async throws -> (envelope: AnalysisEnvelope, image: String?) {
        let descriptor = call.descriptor
        let answer = try await ask(
            id: attempt == 1 ? "analysis-\(call.runID)" : "analysis-\(call.runID)-\(attempt)",
            request: folder.home(folder.request), result: folder.home(folder.result),
            purpose: .init(analysis: descriptor.id, title: descriptor.title, runID: call.runID, workdir: folder.workdir),
            timeout: Self.timeout(of: descriptor))
        guard let data = answer.data, var envelope = try? JSONDecoder().decode(AnalysisEnvelope.self, from: data) else {
            throw Self.silence(of: answer)
        }
        envelope.details = answer.log
        return (envelope, answer.run.image)
    }

    /// How long a run may take on the session: ten times its usual, at
    /// least two minutes, within what a session run may have.
    static func timeout(of descriptor: AnalysisDescriptor) -> Int {
        RunCodeContract.clampTimeout(max(120, descriptor.usualSeconds.upperBound * 10))
    }

    /// The run once Remote Compute has settled it: its watcher reads the
    /// result; this only looks at what it recorded.
    func finished(_ id: String) async throws -> ComputeRun {
        while true {
            try Task.checkCancellation()
            // Cleared, or pushed out of the list by later runs: its result will not be said here.
            guard let run = compute.runs.find(id) else {
                throw AnalysisFailure.failed(code: "noResult", text: "No result came back from the compute session.", details: nil)
            }
            if run.isFinished { return run }
            try await Task.sleep(for: waitStep)
        }
    }

    // MARK: - The check

    /// The title Remote Compute's list gives a check.
    static let checkTitle = "Check the compute environment"

    /// Checks the environment of the session's image now — layers 2 and 3 —
    /// in a scratch folder of its own, removed after, and keeps the report.
    func verify() async throws -> ComputeEnvReport {
        guard let deployer else { throw AnalysisFailure.blocked(.noEngine(.canfar)) }
        let user = username()
        guard !user.isEmpty else { throw AnalysisFailure.blocked(.signedOut) }
        guard compute.current.isConfigured else { throw AnalysisFailure.blocked(.noComputeImage) }
        // The image the check runs on: the session's when one is up.
        let image = await compute.imageForNextRun()
        environment.begin(image)
        defer { environment.end(image) }
        try await deployer.ensureDeployed(user)
        let id = AnalysisRunner.runID()
        let folder = "\(AnalysisRunFolder.scratch)/check-\(id)"
        let request: [String: String?] = ["command": "check", "workdir": "~/\(folder)", "result": "result.json",
                                          "dataURL": await dataURL()]
        try await files.ensureFolder(username: user, path: folder)
        defer { Task { try? await files.removeFolder(username: user, path: folder) } }
        try await upload(try JSONEncoder().encode(request.compactMapValues { $0 }), to: "\(folder)/request.json", as: user)
        let purpose = ComputeRun.Purpose(analysis: "verify_compute_env", title: Self.checkTitle, runID: id, workdir: folder)
        var answer = try await ask(id: "check-\(id)", request: "\(folder)/request.json", result: "\(folder)/result.json",
                                   purpose: purpose, timeout: 180)
        if let data = answer.data, (try? JSONDecoder().decode(AnalysisEnvelope.self, from: data))?.status == .packageChanged {
            try await deployer.redeploy(user)
            answer = try await ask(id: "check-\(id)-2", request: "\(folder)/request.json", result: "\(folder)/result.json",
                                   purpose: purpose, timeout: 180)
        }
        guard let data = answer.data else { throw Self.silence(of: answer) }
        do {
            // Kept as the image the check ran on, as its run says.
            var report = try ComputeEnvReport(check: data, image: answer.run.image ?? image)
            report.userSite = await userSiteFingerprint(of: report, as: user)
            environment.record(report)
            return report
        } catch {
            let said = (try? JSONDecoder().decode(AnalysisEnvelope.self, from: data))?.problem?.text
            throw AnalysisFailure.failed(code: "badCheck", text: said ?? "The check's answer could not be read.", details: answer.log)
        }
    }

    /// Keeps the report a run's check left beside it, if it left one.
    func keepCheck(at path: String, image: String, as user: String) async {
        do {
            guard let data = try await files.readFile(username: user, path: path, maxBytes: RunCodeContract.maxResultBytes) else { return }
            var report = try ComputeEnvReport(check: data, image: image)
            report.userSite = await userSiteFingerprint(of: report, as: user)
            environment.record(report)
        } catch {
            // The run is not failed for its check; the next one checks again.
            Self.logger.error("A run's environment check could not be read: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - The user site (plan 55: a stale trigger)

    /// `~/.local/lib/python3.11/site-packages` for Python "3.11.15": where
    /// `pip install --user` puts packages that may hide the image's.
    static func userSiteFolder(python: String?) -> String? {
        let parts = (python ?? "").split(separator: ".")
        guard parts.count >= 2, Int(parts[0]) != nil, Int(parts[1]) != nil else { return nil }
        return ".local/lib/python\(parts[0]).\(parts[1])/site-packages"
    }

    /// When `report`'s user site last changed, to the second — where the
    /// check found it, else where Python puts it — or "none" when there is
    /// none; nil when it cannot be read: then nothing is concluded from it.
    func userSiteFingerprint(of report: ComputeEnvReport, as user: String) async -> String? {
        guard let userSite, let folder = report.userSitePath ?? Self.userSiteFolder(python: report.python) else { return nil }
        do {
            guard let changed = try await userSite.folderChanged(username: user, path: folder) else { return "none" }
            return String(Int(changed.timeIntervalSince1970.rounded(.down)))
        } catch {
            return nil
        }
    }

    /// A report that holds is stale once the user site has changed since:
    /// a package there may now hide the image's, or stand in for one missing.
    func noteUserSiteChange(on image: String, as user: String) async {
        guard case .verified(let report) = environment.state(of: image, manifest: deployer?.manifestHash),
              let then = report.userSite,
              let now = await userSiteFingerprint(of: report, as: user), now != then else { return }
        environment.markStale(image, .userSiteChanged)
    }

    // MARK: - Plumbing

    /// The last line of `stdout`, unless it was cut short.
    static func lastLine(_ stdout: String?, truncated: Bool) -> Data? {
        guard !truncated, let line = stdout?.split(whereSeparator: \.isNewline).last, !line.isEmpty else { return nil }
        return Data(line.utf8)
    }

    /// The end of a log, where a traceback says what happened.
    static func tail(_ log: String) -> String {
        let trimmed = log.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count > 8000 ? "…" + trimmed.suffix(8000) : trimmed
    }

    func upload(_ data: Data, to path: String, as user: String) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("verbinal-analysis-\(UUID().uuidString)")
        // Off the main actor: a spectrum's table is large.
        try await Task.detached(priority: .userInitiated) { try data.write(to: file) }.value
        defer { try? FileManager.default.removeItem(at: file) }
        try await files.uploadFile(username: user, remotePath: path, fileURL: file)
    }
}
