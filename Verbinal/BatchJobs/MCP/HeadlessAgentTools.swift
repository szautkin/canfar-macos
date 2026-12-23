// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CryptoKit
import Foundation
import VerbinalKit

// MARK: - Shared envelope

/// Wire-encoded environment variable pair. Used by the launch tool's
/// args + payload. JSON `[String: String]` would lose insertion order
/// once decoded into a Swift dictionary, so the agent passes an array
/// of `{key, value}` objects — explicit, ordered, simple.
struct AgentEnvVar: Codable, Sendable, Equatable {
    let key: String
    let value: String
}

// MARK: - launch_headless_job (write)

/// Launch one or more replicas of a headless Skaha batch job. Mirrors
/// the in-app HeadlessLaunchTabView surface — same service path, same
/// auto-applied-via-autonomy-toggle treatment as `launch_session`.
struct LaunchHeadlessJobTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite

    struct Args: Decodable, Sendable {
        let name: String
        let image: String
        var cmd: String?
        var args: String?
        var env: [AgentEnvVar]?
        var cores: Int?
        var ram: Int?
        var gpus: Int?
        var replicas: Int?
        /// Inline Python source to run in the container. When set,
        /// the tool hex-encodes the source server-side and rewrites
        /// `cmd` + `args` + `env` to invoke a bytes-from-hex decoder
        /// — so the agent writes plain Python and never has to
        /// know about Skaha's `=`/`&`/`"`/`$`/newline quirks.
        /// Mutually exclusive with caller-supplied `cmd`/`args`.
        var script: String?
    }

    struct Payload: Codable, Sendable {
        let name: String
        let image: String
        let cmd: String?
        let args: String?
        let env: [AgentEnvVar]
        let cores: Int?
        let ram: Int?
        let gpus: Int?
        let replicas: Int
        /// Raw Python source the applier should upload to VOSpace
        /// before launching. Set by `plan()` when the inline
        /// `script` parameter overflowed the 2 KB hex-env cap;
        /// `nil` for direct cmd/args launches and for hex-inline
        /// scripts that fit. The applier writes it to
        /// `~/.verbinal-scripts/<sha>.py`, rewrites `cmd: "python3"`
        /// + `args: <staged-path>`, then proceeds. Keeps the
        /// "I write Python, the platform handles transport"
        /// experience intact regardless of source length.
        let pendingScriptUpload: String?
    }

    /// What the platform offers in GPUs, from the context the app has; nil
    /// when it has none yet, and Skaha judges (plan 41).
    var offer: @Sendable () async -> GPUOffer? = { nil }

    let definition = AIToolDefinition.withStaticSchema(
        name: "launch_headless_job",
        description: "Launch one or more replicas of a headless Skaha batch job. The `image` MUST be a value returned by `list_session_images` filtered to `type: \"headless\"` — hand-typed strings will fail with HTTP 400 'unknown or private image'. BEFORE picking an image when the user has specific package or capability needs (astropy ≥6, fitsio, photutils, R, CUDA, …), call `find_images_with_packages(...)` first — the platform already knows what's installed in most catalogue images; package-by-name lookup beats picking by image name and discovering missing deps after the job runs. RECOMMENDED for Python work: pass your source as the `script` parameter (any length up to 1 MB). For source ≤ ~1 KB the tool hex-encodes inline; for anything larger the applier auto-stages the source to `~/.verbinal-scripts/<hash>.py` in VOSpace and rewrites cmd/args to invoke the staged file — the agent never has to know which path ran. All the Skaha env quirks (`=`, `&`, `\"`, `$`, newline, 2 KB cap) become invisible to the caller either way. For non-Python or direct-binary work use `cmd`+`args` instead (mutually exclusive with `script`). `cmd` is the binary; `args` is a SINGLE space-separated string Skaha tokenises server-side. `env` is an ordered array of {key, value} pairs — REPLICA_ID and REPLICA_COUNT auto-injected. `replicas` ≥ 2 spawns N parallel containers suffixed `-1, -2, …`. Returns the launched job id(s); partial-replica failure surfaces as backendError with the count that DID land. SCHEDULING — read this BEFORE picking sizes. THE DEFAULT IS 1 CPU / 1 GB RAM / 0 GPU. Omitting `cores`/`ram`/`gpus` ⇒ the tool forces 1/1/0 — the smallest schedulable shape on the CANFAR cluster, which almost always lands on a warm node in <60s. Do NOT pad upward unless you have an empirical reason: 2c/8g and above frequently sit in Pending 15+ minutes (sometimes hours) under shared-cluster pressure, and the proposal summary will surface a SCHEDULING WARNING the user has to approve. For smoke tests, first runs, parameter sweeps, package probing, and any iterative work — keep the defaults. Only ask for more when a previous 1c/1g run actually OOMed or wallclocked out; estimating memory needs in advance is almost always wrong and trades real wall-clock latency for imagined headroom. GPUs are scarce and queue indefinitely on most images — pass `gpus: 1` only when the image is GPU-typed (check `list_session_images` capabilities) AND the workload is genuinely CUDA-bound. SKAHA ENV QUIRKS (rejected by the client validator before send so you get a typed error instead of a silent drop): values cannot contain `=` anywhere (every Python script trips this; use `script`), `&` (numpy `a & b` → use `np.logical_and`), newlines, or exceed 2 KB. Also documented but caller-discipline: `$VAR` is shell-expanded server-side (pass `\\$VAR` for literal), embedded `\"` can corrupt encoding.",
        schema: #"""
        {
          "type": "object",
          "required": ["name", "image"],
          "properties": {
            "name":     { "type": "string", "minLength": 1 },
            "image":    { "type": "string", "minLength": 1 },
            "cmd":      { "type": "string" },
            "args":     { "type": "string" },
            "script":   { "type": "string", "description": "Inline Python source; hex-encoded server-side. Mutually exclusive with cmd/args." },
            "env":      {
              "type": "array",
              "items": {
                "type": "object",
                "required": ["key", "value"],
                "properties": {
                  "key":   { "type": "string", "minLength": 1 },
                  "value": { "type": "string" }
                },
                "additionalProperties": false
              }
            },
            "cores":    { "type": "integer", "minimum": 1, "description": "CPU cores. DEFAULT IF OMITTED: 1 (tool-forced; not Skaha's 2). Anything >1 surfaces a scheduling warning and often sits in Pending 15+ min." },
            "ram":      { "type": "integer", "minimum": 1, "description": "RAM in GB. DEFAULT IF OMITTED: 1 (tool-forced; not Skaha's 8). Anything >1 surfaces a scheduling warning and often sits in Pending 15+ min." },
            "gpus":     { "type": "integer", "minimum": 0, "description": "GPU count: 0, or one the platform offers (its context's options; get_platform_load says how many are free). DEFAULT IF OMITTED: 0. Non-zero asks queue indefinitely on most images; only use with GPU-typed images for genuinely CUDA-bound workloads." },
            "replicas": { "type": "integer", "minimum": 1, "maximum": 50 }
          },
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        guard !args.name.isEmpty, !args.image.isEmpty else {
            throw ToolFailureReason.invalidArgument("`name` and `image` must not be empty")
        }
        let replicas = max(1, args.replicas ?? 1)
        var env = args.env ?? []
        var cmd = args.cmd
        var cliArgs = args.args

        // Inline `script` parameter has two paths depending on
        // size. Small enough to fit in a hex-encoded env value
        // (≤ 2 KB hex ≈ 1 KB Python source) → hex-encode and
        // inject the decoder shim, all server-side; the env
        // round-trip stays transparent. Larger than that →
        // defer to the applier, which uploads the source to
        // VOSpace under the user's `~/.verbinal-scripts/`
        // directory and rewrites cmd/args to invoke the
        // uploaded file. Either way the agent writes plain
        // Python; the size question is invisible.
        // (Mutually exclusive with hand-rolled cmd/args.)
        var pendingScriptUpload: String? = nil
        if let script = args.script {
            if cmd != nil || cliArgs != nil {
                throw ToolFailureReason.invalidArgument(
                    "`script` is mutually exclusive with `cmd`/`args` — pick one"
                )
            }
            // 1 MB hard cap — beyond that the user should be using
            // `upload_text_to_vospace` directly with a meaningful
            // filename, not relying on the auto-stage path that
            // hashes-and-hides the script under
            // `.verbinal-scripts/<sha>.py`.
            let maxScriptBytes = 1024 * 1024
            if script.utf8.count > maxScriptBytes {
                throw ToolFailureReason.invalidArgument(
                    "`script` is \(script.utf8.count) bytes; the inline-script auto-upload path caps at 1 MB. Use `upload_text_to_vospace` with an explicit filename, then launch with `cmd: \"python3\", args: \"/arc/home/.../your-script.py\"`."
                )
            }
            let envKey = "VERBINAL_SCRIPT"
            if env.contains(where: { $0.key == envKey }) {
                throw ToolFailureReason.invalidArgument("env '\(envKey)' is the one `script` uses — pick another name")
            }
            // Hex is two bytes a byte: only what fits 2 KB is encoded.
            if script.utf8.count <= 1024 {
                let hex = Self.hexEncode(script)
                // Fits in env — use the in-band path.
                cmd = "python3"
                cliArgs = "-c exec(bytes.fromhex(__import__('os').environ['\(envKey)']).decode())"
                env.append(AgentEnvVar(key: envKey, value: hex))
            } else {
                // Overflow — applier will upload and rewrite.
                // We leave cmd/args nil here; the applier
                // populates them after the upload completes.
                pendingScriptUpload = script
            }
        }
        try Self.validateEnv(env)

        // Force the smallest schedulable shape (1c/1g/0gpu) when
        // the caller omits any dimension. Skaha's server-side
        // default is 2c/8g/0gpu, which under current CANFAR
        // cluster pressure routinely sits in Pending 15+ minutes
        // before placement. 1c/1g almost always lands on a warm
        // node in under a minute — the right default for the
        // overwhelming majority of jobs (smoke tests, parameter
        // sweeps, light analysis). Callers who genuinely need
        // more must request it explicitly; we surface a warning
        // in the summary so the human approver can catch
        // accidental over-asks.
        let effectiveCores = args.cores ?? 1
        let effectiveRam   = args.ram   ?? 1
        let effectiveGpus  = args.gpus  ?? 0
        if effectiveGpus > 0, let offer = await offer(), !offer.allows(effectiveGpus) {
            throw ToolFailureReason.invalidArgument(offer.offersAny
                ? "gpus \(effectiveGpus) is not offered: 0, or one of \(offer.described)."
                : "This platform offers no GPUs.")
        }

        let payload = Payload(
            name: args.name, image: args.image,
            cmd: cmd, args: cliArgs, env: env,
            cores: effectiveCores, ram: effectiveRam, gpus: effectiveGpus,
            replicas: replicas,
            pendingScriptUpload: pendingScriptUpload
        )
        let oversized = effectiveCores > 1 || effectiveRam > 1 || effectiveGpus > 0
        let warning = oversized
            ? " ⚠ SCHEDULING WARNING: \(effectiveCores)c/\(effectiveRam)g/\(effectiveGpus)gpu often sits in Pending 15+ min on the shared cluster; use 1c/1g/0gpu for first runs and smoke tests."
            : ""
        let summary: String
        if replicas == 1 {
            summary = "Launch headless job '\(args.name)' — image: \(args.image) (\(effectiveCores)c/\(effectiveRam)g/\(effectiveGpus)gpu)\(warning)"
        } else {
            summary = "Launch \(replicas) headless replicas of '\(args.name)' — image: \(args.image) (\(effectiveCores)c/\(effectiveRam)g/\(effectiveGpus)gpu each)\(warning)"
        }
        return try ProposalPlan.encoding(
            kind: "launch_headless_job",
            summary: summary,
            payload: payload
        )
    }

    // MARK: - Env validation

    /// Reject env values that hit any of Skaha's known server-side
    /// parser bugs *before* the request leaves the client, so the
    /// agent sees a typed `invalidArgument` instead of a silent
    /// truncation, an executor `KeyError`, or worse — a job that
    /// runs with mis-parsed arguments and produces garbage results.
    ///
    /// Each rule encodes a quirk we've directly observed:
    ///
    ///   * **Length**: env values over ~2 KB get silently dropped
    ///     somewhere between the form encoder and Kubernetes. The
    ///     2026-05-13 QA pass measured 14-byte values passing and
    ///     ~3.5 KB values vanishing; we cap at 2 KB to keep a
    ///     comfortable margin under Skaha's actual (undocumented)
    ///     threshold.
    ///   * **`&` character**: Skaha appears to re-form-decode once
    ///     server-side, so a literal `&` in the value reads as a
    ///     field separator and everything after is dropped.
    ///     Percent-encoding at the client doesn't help. Common in
    ///     numpy boolean-AND expressions; rewrite as
    ///     `np.logical_and(...)`.
    ///   * **`$VAR`** / **`"`** / trailing `=`: already documented
    ///     in the tool description; we don't reject these (legitimate
    ///     uses exist for `$` in shell-evaluated values) but the
    ///     description tells callers to escape or substitute.
    ///
    /// REPLICA_ID / REPLICA_COUNT are auto-injected and bypass this
    /// validator (they're integers, no quirks possible).
    static func validateEnv(_ env: [AgentEnvVar]) throws {
        let maxValueBytes = 2048
        for pair in env {
            // Sent as `KEY=VALUE` in a form field: nothing in the name may split it.
            if pair.key.isEmpty || pair.key.contains(where: { $0 == "=" || $0 == "&" || $0.isWhitespace }) {
                throw ToolFailureReason.invalidArgument(
                    "env key '\(pair.key)' must be a name without '=', '&' or white space")
            }
            let valueBytes = pair.value.utf8.count
            if valueBytes > maxValueBytes {
                throw ToolFailureReason.invalidArgument(
                    "env value for key '\(pair.key)' is \(valueBytes) bytes; Skaha silently drops values larger than ~2 KB. Pass the source as the `script` parameter (which hex-encodes server-side) or stage the payload via VOSpace / a file inside the image."
                )
            }
            if pair.value.contains("&") {
                throw ToolFailureReason.invalidArgument(
                    "env value for key '\(pair.key)' contains an unescaped '&' character. Skaha's server-side form parser misreads it as a field separator and drops everything after. Common cause: numpy boolean-AND in a Python heredoc — substitute `np.logical_and(a, b)` for `a & b`, or pass the source via the `script` parameter which hex-encodes around all five quirks."
                )
            }
            // 2026-05-13 QA finding F-2026-05-13-B: an `=` *anywhere*
            // in the env value silently drops the entire variable
            // server-side, not just a trailing `=` as the earlier
            // tool description claimed. Confirmed by isolated probe
            // jobs `lr5lzbpq` (value `a=1\nb=2` → MISSING) and
            // `vf3yad27` (value `abc=xyz` → MISSING). Every real
            // Python script contains `=` (assignment, comparison,
            // kwargs), so the documented "pass script via env" path
            // is unusable for real workloads without an encoding
            // shim. Reject here so the agent doesn't burn a job
            // discovering this manually.
            if pair.value.contains("=") {
                throw ToolFailureReason.invalidArgument(
                    "env value for key '\(pair.key)' contains '='. Skaha silently drops env values containing '=' anywhere (not just trailing) — every real Python script trips this. Pass the source as the `script` parameter on this tool, which hex-encodes around the bug; or, for shorter values, substitute `=` with another delimiter and split inside the container."
                )
            }
            if pair.value.unicodeScalars.contains(where: { $0 == "\n" || $0 == "\r" }) {
                throw ToolFailureReason.invalidArgument(
                    "env value for key '\(pair.key)' contains a newline. Skaha's form parser terminates the value at the first newline. Use the `script` parameter for multi-line code, or join with `\\n` literals if the value is data."
                )
            }
        }
    }

    /// Hex-encode a UTF-8 string as a continuous `[0-9a-f]+`
    /// sequence. The output alphabet contains none of Skaha's
    /// problem characters (`=`, `&`, `"`, `$`, newline), so a
    /// hex-encoded payload survives transit verbatim. Container
    /// decodes back with `bytes.fromhex(...).decode()` — see the
    /// `script` parameter wiring on `launch_headless_job`.
    static func hexEncode(_ s: String) -> String {
        hexEncode(bytes: s.utf8)
    }

    static func hexEncode(bytes: some Sequence<UInt8>) -> String {
        let digits = Array("0123456789abcdef".utf8)
        var hex: [UInt8] = []
        hex.reserveCapacity(bytes.underestimatedCount * 2)
        for byte in bytes {
            hex.append(digits[Int(byte >> 4)])
            hex.append(digits[Int(byte & 0x0F)])
        }
        return String(decoding: hex, as: UTF8.self)
    }
}

struct LaunchHeadlessJobApplier: ProposalApplier, ResultReportingApplier {
    let kind = "launch_headless_job"
    /// What a failed launch leaves to check: it may have been made all the same.
    static let checkAdvice = "it may have been made all the same: list_headless_jobs shows whether it was, and applying it again looks first and launches nothing if it was"
    /// Launches through `HeadlessLaunches`, as the Batch Jobs form does, so
    /// the launch is on the activity bar as the assistant's (plan 19 T1).
    let launch: @Sendable (_ params: HeadlessLaunchParams, _ checkFirst: Bool) async throws -> HeadlessLaunches.Launched
    let recentLaunchStore: RecentLaunchStore
    let activity: AgentActivityStore
    /// Notes the jobs as the assistant's, so the history says so when they
    /// end (plan 17 A2).
    var history: JobHistoryStore?
    /// VOSpace handle for the auto-script-stage path. Optional —
    /// instances built before the auto-stage feature shipped (or
    /// in tests that don't need it) can leave it `nil` and just
    /// won't support `pendingScriptUpload` payloads.
    let vospace: VOSpaceBrowserService?
    /// Username resolver, MainActor-hopped. Used by the auto-
    /// stage path to build the VOSpace target path.
    let username: (@Sendable () async -> String)?

    func apply(_ proposal: PendingProposal) async throws {
        _ = try await applyReturningResult(proposal)
    }

    /// The launched jobs' ids — the first as `id`, all as `succeeded` —
    /// for `get_headless_job` and the history (QA N3).
    func applyReturningResult(_ proposal: PendingProposal) async throws -> Data {
        var payload = try JSONDecoder().decode(LaunchHeadlessJobTool.Payload.self, from: proposal.payload)

        // Auto-stage long scripts to VOSpace. The `script` plan
        // step decided this couldn't fit in the env (>2 KB hex);
        // upload it now under a deterministic content-addressed
        // path so repeated identical scripts don't pile up
        // garbage in the user's storage. Rewrites cmd/args to
        // invoke the staged file.
        if let source = payload.pendingScriptUpload {
            guard let vospace, let username else {
                throw ProposalApplyError.backendError(
                    "auto-stage requires VOSpace; the applier was built without one — fallback: pass cmd/args directly to `launch_headless_job`"
                )
            }
            let user = await username()
            guard !user.isEmpty else {
                throw ProposalApplyError.backendError("auto-stage needs a username; user is not authenticated")
            }
            let hashHex = Self.shortHash(source)
            let folderPath = ".verbinal-scripts"
            let filename = "\(hashHex).py"
            // Make the parent folder idempotently — Skaha returns
            // a benign error if it already exists.
            _ = try? await vospace.createFolder(
                username: user,
                parentPath: "",
                folderName: folderPath
            )
            let stagingURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("verbinal-script-\(UUID().uuidString).py")
            guard let data = source.data(using: .utf8) else {
                throw ProposalApplyError.backendError("could not encode script as UTF-8 for staging")
            }
            do {
                try data.write(to: stagingURL, options: .atomic)
            } catch {
                throw ProposalApplyError.backendError("could not stage script to temp file: \(error.localizedDescription)")
            }
            defer { try? FileManager.default.removeItem(at: stagingURL) }
            do {
                try await withApplierTimeout(seconds: 120, label: "auto-stage script") {
                    try await vospace.uploadFile(
                        username: user,
                        remotePath: "\(folderPath)/\(filename)",
                        fileURL: stagingURL
                    )
                }
            } catch let pa as ProposalApplyError {
                throw pa
            } catch {
                throw ProposalApplyError.backendError("auto-stage upload failed: \(error.localizedDescription)")
            }
            let containerPath = "/arc/home/\(user)/\(folderPath)/\(filename)"
            // Rebuild the payload with the staged-script cmd/args
            // and clear the upload marker so a hypothetical
            // re-apply (e.g. user dragged from the strip) doesn't
            // re-upload the same content.
            payload = LaunchHeadlessJobTool.Payload(
                name: payload.name, image: payload.image,
                cmd: "python3", args: containerPath,
                env: payload.env,
                cores: payload.cores, ram: payload.ram, gpus: payload.gpus,
                replicas: payload.replicas,
                pendingScriptUpload: nil
            )
        }

        let params = HeadlessLaunchParams(
            name: payload.name,
            image: payload.image,
            cmd: payload.cmd,
            args: payload.args,
            env: payload.env.map { .init(key: $0.key, value: $0.value) },
            cores: payload.cores,
            ram: payload.ram,
            gpus: payload.gpus,
            replicas: payload.replicas
        )

        let launched: HeadlessLaunches.Launched
        do {
            // Tried again after it failed, it looks first (plan 30 W4).
            launched = try await launch(params, ApplyAttempt.isRetry)
        } catch let failure as HeadlessLaunchError {
            // Persist what DID land so the user / agent can reason about
            // the partial state.
            if case .partialReplicaFailure(let launched, let failedAt, _) = failure {
                // Those this attempt made are the ones just before the one that failed.
                await persist(ids: launched, firstReplica: max(0, failedAt - launched.count),
                              payload: payload, proposal: proposal)
                throw ProposalApplyError.backendError(
                    "\(failure.localizedDescription) (ids: \(launched.joined(separator: ", ")))")
            }
            throw ProposalApplyError.backendError(failure.localizedDescription)
        } catch {
            throw ProposalApplyError.backendError("headless launch failed: \(error.localizedDescription) — \(Self.checkAdvice)")
        }

        let launchedIDs = launched.ids
        await persist(ids: launchedIDs, firstReplica: 0, payload: payload, proposal: proposal)
        let extra = launched.alreadyMade
            ? AutoAppliedAck.Extra.unchanged(id: launchedIDs.first, succeeded: launchedIDs, "the last attempt failed, but CANFAR had made it all the same: \(launchedIDs.joined(separator: ", ")); nothing new was launched")
            : AutoAppliedAck.Extra(id: launchedIDs.first, succeeded: launchedIDs)
        return (try? JSONEncoder().encode(extra)) ?? Data()
    }

    /// 12-hex-char content-address derived from the script
    /// source. Stable per source string, across launches of Verbinal
    /// too, so retries / re-runs of identical content reuse the staged
    /// file in VOSpace (`.verbinal-scripts/<hash>.py`) rather than pile
    /// up duplicates.
    static func shortHash(_ s: String) -> String {
        LaunchHeadlessJobTool.hexEncode(bytes: SHA256.hash(data: Data(s.utf8)).prefix(6))
    }

    @MainActor
    private func persist(
        ids: [String],
        firstReplica: Int,
        payload: LaunchHeadlessJobTool.Payload,
        proposal: PendingProposal
    ) async {
        let attribution = AgentAttribution.from(proposal: proposal)
        history?.noteLaunch(ids: ids, by: .agent)
        let launches = ids.indices.map { index in
            RecentLaunch(
                name: HeadlessService.replicaName(payload.name, firstReplica + index, of: payload.replicas),
                type: "headless",
                image: payload.image,
                imageLabel: payload.image,
                project: "",
                resourceType: payload.cores != nil ? "fixed" : "flexible",
                cores: payload.cores ?? 0,
                ram: payload.ram ?? 0,
                gpus: payload.gpus ?? 0,
                launchedAt: Date(),
                agentAttribution: attribution
            )
        }
        recentLaunchStore.save(launches)
        activity.append(.applied(proposal: proposal, kind: kind))
    }
}

// MARK: - list_headless_jobs (read)

struct ListHeadlessJobsTool: JSONReadTool {
    struct Args: Decodable, Sendable {
        var phase: String?
        var contains: String?
        var limit: Int?
        var cursor: String?
    }

    struct Output: Encodable, Sendable {
        /// Every job, and how many in each phase — whatever the page shows.
        let total: Int
        let counts: [String: Int]
        /// The jobs that match `phase` and `contains`.
        let matching: Int
        let jobs: [Entry]
        let next: String?
        struct Entry: Encodable, Sendable {
            let id: String
            let name: String
            let status: String
            let image: String
            let imageLabel: String
            let startedTime: String
            let expiresTime: String
            let memoryAllocated: String
            let cpuAllocated: String
            let gpuAllocated: String
            /// `pending`, `running`, `completed`, `failed`, or `unknown`.
            /// Derived from `status` to spare the agent a parse step.
            let phase: String
            /// Set only by get_headless_job for a job CANFAR no longer lists:
            /// `history`, with what the job history kept (plan 36 2.7).
            var source: String? = nil
            var finishedAt: String? = nil
            var failureReason: String? = nil
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "list_headless_jobs",
        description: "List the user's headless Skaha batch jobs (any status: pending/running/completed/failed), newest first, 200 at a time: pass `next` back as `cursor`. `total` and `counts` (by phase) cover every job whatever the page; `phase` and `contains` (words of the name, image or id) narrow the list. Use to check status across replicas after `launch_headless_job`. For a single job by id, use `get_headless_job`.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "phase": { "type": "string", "enum": ["pending", "running", "completed", "failed", "unknown"], "description": "Only the jobs in this phase." },
            "contains": { "type": "string", "description": "Only the jobs whose name, image or id holds these words." },
            "limit": { "type": "integer", "minimum": 1, "maximum": 500 },
            "cursor": { "type": "string", "description": "`next` from the last answer." }
          },
          "additionalProperties": false
        }
        """#
    )

    let fetch: @Sendable () async throws -> [HeadlessJob]

    func handle(_ args: Args, context: AIToolContext) async throws -> Output {
        try ToolPage.check(cursor: args.cursor)
        let jobs: [HeadlessJob]
        do {
            jobs = try await fetch()
        } catch {
            throw ToolFailureReason.backendError(error.localizedDescription)
        }
        return Self.output(jobs, args)
    }

    static func output(_ jobs: [HeadlessJob], _ args: Args) -> Output {
        let words = args.contains?.lowercased().split(separator: " ").map(String.init) ?? []
        let matching = jobs
            .filter { job in
                (args.phase.map { phase(of: job) == $0 } ?? true)
                    && words.allSatisfy { word in
                        [job.name, job.image, job.id].contains { $0.lowercased().contains(word) }
                    }
            }
            .sorted { ($0.startedTime, $0.id) > ($1.startedTime, $1.id) }
        let page = ToolPage(total: matching.count, cursor: args.cursor, limit: args.limit)
        return Output(
            total: jobs.count,
            counts: Dictionary(grouping: jobs, by: phase(of:)).mapValues(\.count),
            matching: matching.count,
            jobs: matching[page.range].map(entry(from:)),
            next: page.next)
    }

    static func entry(from job: HeadlessJob) -> Output.Entry {
        Output.Entry(
            id: job.id,
            name: job.name,
            status: job.status,
            image: job.image,
            imageLabel: job.imageLabel,
            startedTime: job.startedTime,
            expiresTime: job.expiresTime,
            memoryAllocated: job.memoryAllocated,
            cpuAllocated: job.cpuAllocated,
            gpuAllocated: job.gpuAllocated,
            phase: phase(of: job)
        )
    }

    private static func phase(of job: HeadlessJob) -> String {
        if job.isPending   { return "pending" }
        if job.isRunning   { return "running" }
        if job.isCompleted { return "completed" }
        if job.isFailed    { return "failed" }
        return "unknown"
    }
}
