// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 95's oracle O5 (FramingOracleTests, ResilientBridgeTests) and plan 96's O6 (EventsOracleTests,
// EventsBridgeOracleTests): read docs/oracles.md before changing it.

import Foundation

/// What an assistant launches as Verbinal's MCP server (`Verbinal mcp`): it
/// relays between the assistant (stdio) and the running app (socket), and
/// keeps the assistant's session alive while the app is not there.
///
/// An assistant that finds a server failing its handshake gives up on it for
/// the session, and one whose server exits loses its tools until reconnected
/// by hand. So while Verbinal is closed the bridge answers the handshake
/// itself, lists the tools the app listed last time, and answers each call
/// with a tool error saying what to open — something the assistant reads,
/// not a protocol error. When the app appears it replays the assistant's
/// handshake to it, and the assistant is told its tool list changed when the
/// app's is another than the one it had (plan 96 tier 0: the bridge holds the
/// assistant's subscriptions); when the app quits mid-call, every request it
/// was holding gets an answer. Its streams of events it keeps across the
/// app's restarts, and asks for again from where each had got to (tier 3). Its streams of events it keeps across the
/// app's restarts, and asks for again from where each had got to (tier 3).
///
/// It ends with its client (plan 52): when the client hangs up, when the
/// app closes it, or when its owner calls `stop` — the client gone.
public actor ResilientBridge {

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

    private let client: any MCPTransport
    private let connect: @Sendable () async -> (any MCPTransport)?
    private let manifest: ToolManifestCache
    private let configuration: Configuration
    private let log: @Sendable (String) -> Void

    private var app: (any MCPTransport)?
    /// Bumped per app connection so a late frame from a closed one is ignored.
    private var generation = 0
    /// The assistant's own `initialize`, replayed to each new app connection.
    private var clientInitialize: JSONRPCRequest?
    private var clientSentInitialized = false
    /// Requests relayed to the app and not yet answered, by id → method.
    private var pending: [JSONRPCID: String] = [:]
    private var handshake: (id: JSONRPCID, waiter: CheckedContinuation<JSONRPCResponse?, Never>)?
    private var reconnecting: Task<Void, Never>?
    /// Since when the app has been away; nil while attached.
    private var awaySince: ContinuousClock.Instant?
    /// Ends the wait before the next look for the app (`appMayBeBack`).
    private var waker: ResumeOnce?
    /// Why the relay is ending; nil while it relays (plan 52 A4).
    private var stopReason: String?
    /// `run()`, waiting for the client to hang up or `stop`.
    private var finished: ResumeOnce?
    /// Made once: each connection introduces the relay with it first, so the
    /// app continues this assistant's session after a restart (plan 34 S).
    private let relaySecret = AgentSession.newRelaySecret()
    /// The client's subscriptions (2026-07-28), held here because they
    /// outlive the app's restarts (plan 96 tier 0).
    private var listeners = ListSubscriptions()
    /// The fingerprint of the last tool list the client got or was told of.
    /// Each connection tells the app, which tells the client when its list
    /// is another; nil until the client has had one.
    private var toolsSeen: String?
    /// The client's streams of events, kept across the app's restarts (plan 96 tier 3).
    private var streams: HeldStreams
    /// Each stream's heartbeats while the app is away.
    private let beats = StreamBeats()

    public init(client: any MCPTransport,
                connect: @escaping @Sendable () async -> (any MCPTransport)?,
                manifest: ToolManifestCache,
                configuration: Configuration,
                log: @escaping @Sendable (String) -> Void = { _ in }) {
        self.client = client
        self.connect = connect
        self.manifest = manifest
        self.configuration = configuration
        self.log = log
        streams = HeldStreams(heartbeats: configuration.eventHeartbeats, heartbeat: configuration.eventHeartbeat)
    }

    /// Relays until the assistant hangs up, or the relay is stopped.
    public func run() async {
        guard stopReason == nil else { return }
        let first = Task { if await !self.attach() { self.startReconnecting() } }
        await Self.wait(for: first, atMost: configuration.firstConnectGrace)
        let relaying = Task { await self.relayClient() }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            finished = ResumeOnce(done)
            if stopReason != nil { finished?.resume() }
        }
        relaying.cancel()
        reconnecting?.cancel()
        waker?.resume()
        await app?.close()
    }

    private func relayClient() async {
        do {
            for try await frame in client.incoming { await fromClient(frame) }
        } catch {
            log("client stream ended: \(error)")
        }
        finished?.resume()
    }

    /// Ends the relay (plan 52 A4): every request the app was holding is
    /// answered with `reason`, the app's link closes, and `run()` returns.
    public func stop(_ reason: String) async {
        guard stopReason == nil else { return }
        stopReason = reason
        log("stopping: \(reason)")
        reconnecting?.cancel()
        reconnecting = nil
        waker?.resume()
        abandonHandshake()
        await answerPending { _ in reason }
        // Each subscription ends with its answer, so the client knows it ended on purpose.
        for frame in listeners.closeAll() { await sendToClient(frame) }
        beats.stopAll()
        for frame in streams.endAll(because: reason) { await sendToClient(frame) }
        if let app {
            self.app = nil
            generation += 1
            await app.close()
        }
        finished?.resume()
    }

    /// Something changed where the app announces itself: look now rather
    /// than at the next try (plan 52 A2).
    public func appMayBeBack() {
        waker?.resume()
    }

    // MARK: - Assistant → app

    private func fromClient(_ frame: Data) async {
        // An empty line is a keep-alive, no message: never passed on, where the app
        // dropped each one as a malformed frame (plan 95 D28).
        if frame.allSatisfy({ $0 == 0x20 || $0 == 0x09 || $0 == 0x0D }) { return }
        let request = try? JSONDecoder().decode(JSONRPCRequest.self, from: frame)
        let isRequest = request.map { $0.id != .null } ?? false
        if let request, request.method == "initialize", isRequest { clientInitialize = request }
        if request?.method == "notifications/initialized" { clientSentInitialized = true }

        if let stopReason {
            if let request, isRequest {
                await send(.failure(id: request.id, error: JSONRPCErrorPayload(
                    code: JSONRPCErrorCode.serviceUnavailable, message: stopReason)))
            }
            return
        }
        // Subscriptions are the bridge's: the app never sees them (plan 96 tier 0).
        if let request, isRequest, request.method == ListSubscriptions.method {
            await listen(request)
            return
        }
        if let request, isRequest, request.method == EventsWire.stream {
            await openStream(request, frame)
            return
        }
        if let request, !isRequest, request.method == ListSubscriptions.cancelled,
           let id = ListSubscriptions.cancelledRequest(request.params) {
            if listeners.cancel(id) { return }
            // A request cancelled is never answered: not by the app, nor by the bridge when the app goes.
            pending[id] = nil
            // A stream is forgotten; its beat, finding it gone, ends. The app, when there, is told.
            streams.cancel(id)
        }
        if let app {
            // Recorded before sending: the answer can arrive while `send` awaits.
            if let request, isRequest { pending[request.id] = request.method }
            do {
                try await app.send(frame)
                return
            } catch {
                log("app send failed: \(error)")
                if let request, isRequest { pending[request.id] = nil }
                await appClosed(generation: generation)
            }
        }
        // Detached. Notifications need no answer; anything unparseable is
        // left for the app to reject once it is back.
        guard let request, isRequest else { return }
        await answerWhileClosed(request)
    }

    private func answerWhileClosed(_ request: JSONRPCRequest) async {
        let message = configuration.closedMessage
        let handshake = [message, configuration.instructions].compactMap { $0 }.joined(separator: " ")
        // A modern request (2026-07-28) declares its version; it is answered
        // in its own shape, and a version Verbinal does not speak refused
        // (plan 25 V).
        let declared = MCPProtocol.declaredVersion(in: request.params)
        if let declared, !MCPProtocol.supported.contains(declared) {
            await send(MCPProtocol.unsupported(id: request.id, requested: declared))
            return
        }
        let modern = declared != nil
        switch request.method {
        case "server/discover":
            await reply(request.id, DiscoverResult(capabilities: ServerCapabilities(
                tools: .init(listChanged: true), extensions: [EventsWire.extensionID: .object([:])]),
                                                   instructions: handshake), modern: true)
        case EventsWire.list:
            // The events Verbinal listed last, as the tools: the bridge's own two are among them.
            if let events = manifest.loadEvents() {
                await reply(request.id, JSONValue.object(["resultType": .string("complete"), "events": events]))
            } else {
                await send(.failure(id: request.id, error: JSONRPCErrorPayload(
                    code: JSONRPCErrorCode.serviceUnavailable, message: message)))
            }
        case "initialize":
            let version = request.params
                .flatMap { try? JSONDecoder().decode(InitializeParams.self, from: $0) }?
                .protocolVersion ?? "2025-06-18"
            await reply(request.id, InitializeResult(
                protocolVersion: version,
                capabilities: ServerCapabilities(
                    tools: .init(listChanged: true),
                    resources: .init(subscribe: false, listChanged: false),
                    logging: .object([:])),
                serverInfo: ServerInfo(name: configuration.serverName, version: configuration.serverVersion),
                instructions: handshake))
        case "tools/list":
            let tools = manifest.load()
            toolsSeen = ToolsFingerprint.of(tools)
            await reply(request.id, ListToolsResult(tools: tools), modern: modern, isList: true)
        case "tools/call":
            await reply(request.id, CallToolResult(content: [.text(message)], isError: true), modern: modern)
        case "resources/list":
            await reply(request.id, ListResourcesResult(resources: []), modern: modern, isList: true)
        case "ping", "logging/setLevel":
            await reply(request.id, JSONValue.object([:]))
        default:
            await send(.failure(id: request.id, error: JSONRPCErrorPayload(
                code: JSONRPCErrorCode.serviceUnavailable, message: message)))
        }
    }

    // MARK: - App → assistant

    private func fromApp(_ frame: Data, generation gen: Int) async {
        guard gen == generation else { return }
        let object = (try? JSONSerialization.jsonObject(with: frame)) as? [String: Any]
        // The app closing this relay: for the relay, not the assistant.
        if let reason = AgentSession.closeReason(object) {
            await stop(reason)
            return
        }
        // The app's list changed: the bridge tells its client, as the client asked (plan 96 tier 0).
        if object?["method"] as? String == ListSubscriptions.toolsChanged {
            if let fingerprint = ListSubscriptions.fingerprint(in: object) { toolsSeen = fingerprint }
            await toolsChanged()
            return
        }
        // A held stream's frame: kept track of, and passed on as the stream needs (plan 96 tier 3).
        if let object, let frames = streams.fromApp(object, frame) {
            for frame in frames { await sendToClient(frame) }
            return
        }
        let isResponse = object != nil && object?["method"] == nil
        if isResponse, let response = try? JSONDecoder().decode(JSONRPCResponse.self, from: frame) {
            if let handshake, handshake.id == response.id {
                self.handshake = nil
                handshake.waiter.resume(returning: response)
                return
            }
            switch pending.removeValue(forKey: response.id) {
            case "tools/list"?:
                if let result = response.result, let list = try? JSONDecoder().decode(ListToolsResult.self, from: result) {
                    manifest.save(list.tools)
                    toolsSeen = ToolsFingerprint.of(list.tools)
                }
            case EventsWire.list?:
                if let result = response.result,
                   case .object(let answer)? = try? JSONDecoder().decode(JSONValue.self, from: result),
                   let events = answer["events"] {
                    manifest.saveEvents(events)
                }
            default:
                break
            }
        }
        do { try await client.send(frame) } catch { log("client send failed: \(error)") }
    }

    private func appClosed(generation gen: Int) async {
        guard gen == generation, app != nil || handshake != nil else { return }
        log("app connection closed")
        app = nil
        abandonHandshake()
        let closed = configuration.closedMessage
        await answerPending { method in "Verbinal closed before answering \(method). \(closed)" }
        // The streams stay: told the bridge lost Verbinal, as each asked, and beating until it is back.
        for frame in streams.appClosed() { await sendToClient(frame) }
        for (id, every) in streams.beating { startBeating(id, every: every) }
        startReconnecting()
    }

    /// Answers every request the app was holding, each with what `message`
    /// says for its method.
    private func answerPending(_ message: (String) -> String) async {
        let unanswered = pending
        pending.removeAll()
        for (id, method) in unanswered {
            await send(.failure(id: id, error: JSONRPCErrorPayload(
                code: JSONRPCErrorCode.serviceUnavailable, message: message(method))))
        }
    }

    // MARK: - Connecting

    /// Connects to the app, introduces the relay and, when the assistant has
    /// already shaken hands with the bridge, replays that handshake. True
    /// once relaying.
    private func attach() async -> Bool {
        guard let link = await connect() else { return false }
        generation += 1
        let gen = generation
        Task { [weak self] in
            do {
                for try await frame in link.incoming { await self?.fromApp(frame, generation: gen) }
            } catch {}
            await self?.appClosed(generation: gen)
        }
        do {
            try await link.send(AgentSession.relayIntroduction(secret: relaySecret, identity: configuration.identity,
                                                               tools: toolsSeen))
        } catch {
            generation += 1
            await link.close()
            return false
        }
        if let initialize = clientInitialize {
            guard await replay(initialize, over: link, generation: gen) else {
                generation += 1   // the link is abandoned; ignore what it still sends
                await link.close()
                return false
            }
        }
        app = link
        awaySince = nil
        log("attached to the app")
        // Each stream asked for again, from where it had got to; the app answers with its `active`.
        beats.stopAll()
        for request in streams.resubscriptions() {
            do { try await link.send(request) } catch { log("app send failed: \(error)") }
        }
        // Whether the client's tool list is the app's, the app decides from the introduction: it says
        // so when it is another (plan 96 tier 0).
        return true
    }

    private func replay(_ initialize: JSONRPCRequest, over link: any MCPTransport, generation gen: Int) async -> Bool {
        let id = JSONRPCID.string("verbinal-bridge-handshake-\(gen)")
        let replayed = JSONRPCRequest(id: id, method: initialize.method, params: initialize.params)
        guard let bytes = try? JSONEncoder().encode(replayed) else { return false }
        let timeout = configuration.handshakeTimeout
        let response: JSONRPCResponse? = await withCheckedContinuation { waiter in
            handshake = (id, waiter)
            Task { [weak self] in
                do { try await link.send(bytes) } catch { await self?.abandonHandshake(id) }
                try? await Task.sleep(for: timeout)
                await self?.abandonHandshake(id)
            }
        }
        guard let response, response.error == nil else {
            // Asking again would only ask the person again.
            if response?.error?.code == JSONRPCErrorCode.sessionNotApproved {
                await stop("Verbinal did not approve this assistant.")
            }
            return false
        }
        if clientSentInitialized {
            let note = #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#
            try? await link.send(Data(note.utf8))
        }
        return true
    }

    /// Ends the handshake being replayed, if it is `id`'s — or any, without one.
    private func abandonHandshake(_ id: JSONRPCID? = nil) {
        guard let handshake, id == nil || handshake.id == id else { return }
        self.handshake = nil
        handshake.waiter.resume(returning: nil)
    }

    private func startReconnecting() {
        guard reconnecting == nil, stopReason == nil else { return }
        if awaySince == nil { awaySince = .now }
        reconnecting = Task { [weak self] in
            while !Task.isCancelled {
                await self?.pauseBeforeLooking()
                guard let self, !Task.isCancelled else { return }
                if await self.reconnectOnce() { return }
            }
        }
    }

    /// Waits until the next look for the app, or until `appMayBeBack`.
    private func pauseBeforeLooking() async {
        let interval = Self.retryInterval(away: awaySince.map { ContinuousClock.now - $0 } ?? .zero, configuration)
        await withCheckedContinuation { (next: CheckedContinuation<Void, Never>) in
            let once = ResumeOnce(next)
            waker = once
            Task { try? await Task.sleep(for: interval); once.resume() }
        }
        waker = nil
    }

    /// How long to wait before looking again, the app away for `away`:
    /// often at first, then patiently (plan 52 A2).
    static func retryInterval(away: Duration, _ configuration: Configuration) -> Duration {
        away < configuration.patience ? configuration.reconnectInterval : configuration.patientReconnectInterval
    }

    /// One attempt; true when the loop should stop.
    private func reconnectOnce() async -> Bool {
        if await attach() || stopReason != nil {
            reconnecting = nil
            return true
        }
        return false
    }

    /// Returns when `task` finishes or `limit` passes, whichever is first;
    /// `task` itself carries on.
    private static func wait(for task: Task<Void, Never>, atMost limit: Duration) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let once = ResumeOnce(continuation)
            Task { await task.value; once.resume() }
            Task { try? await Task.sleep(for: limit); once.resume() }
        }
    }

    // MARK: - Sending

    private func reply<Body: Encodable>(_ id: JSONRPCID, _ body: Body, modern: Bool = false, isList: Bool = false) async {
        do {
            var result = try JSONEncoder().encode(body)
            if modern {
                result = MCPProtocol.modernized(result, server: ServerInfo(name: configuration.serverName,
                                                                           version: configuration.serverVersion), isList: isList)
            }
            await send(.success(id: id, result: result))
        } catch {
            await send(.failure(id: id, error: JSONRPCErrorPayload(
                code: JSONRPCErrorCode.internalError, message: "\(error)")))
        }
    }

    private func send(_ response: JSONRPCResponse) async {
        guard let bytes = try? JSONEncoder().encode(response) else { return }
        do { try await client.send(bytes) } catch { log("client send failed: \(error)") }
    }

    private func sendToClient(_ frame: Data) async {
        do { try await client.send(frame) } catch { log("client send failed: \(error)") }
    }

    // MARK: - Streams of events (plan 96 tier 3)

    /// A client's `events/stream`: passed on to the app, which serves it, or, the app away, confirmed here
    /// and asked of the app when it is back. An id is one stream's while it is open.
    private func openStream(_ request: JSONRPCRequest, _ frame: Data) async {
        if let refused = streams.refusal(request) { return await sendToClient(refused) }
        guard let app else {
            await sendToClient(streams.openedWhileAway(request))
            if let every = streams.beating.first(where: { $0.id == request.id })?.every { startBeating(request.id, every: every) }
            return
        }
        streams.relayed(request)
        do { try await app.send(frame) } catch {
            log("app send failed: \(error)")
            await appClosed(generation: generation)
        }
    }

    private func startBeating(_ id: JSONRPCID, every milliseconds: Int) {
        beats.start(id, every: milliseconds) { [weak self] in await self?.beat(id) ?? false }
    }

    /// A heartbeat of the bridge's own while the app is away: false once there is none to send.
    private func beat(_ id: JSONRPCID) async -> Bool {
        guard app == nil, let frame = streams.heartbeat(id) else { return false }
        await sendToClient(frame)
        return true
    }

    // MARK: - Subscriptions (plan 96 tier 0)

    /// A `subscriptions/listen`: confirmed, then open — nothing for it comes before its confirmation.
    private func listen(_ request: JSONRPCRequest) async {
        if let declared = MCPProtocol.declaredVersion(in: request.params), !MCPProtocol.supported.contains(declared) {
            await send(MCPProtocol.unsupported(id: request.id, requested: declared))
            return
        }
        let tools = ListSubscriptions.asksForTools(request.params)
        await sendToClient(ListSubscriptions.acknowledgment(request.id, tools: tools))
        listeners.open(request.id, tools: tools)
    }

    /// The tool list changed: each subscription that asked is told; a client on the older handshake,
    /// which has none, is told plainly; anyone else, nothing.
    private func toolsChanged() async {
        let notices = listeners.toolsChangedNotices()
        if !notices.isEmpty {
            for notice in notices { await sendToClient(notice) }
        } else if clientInitialize != nil {
            await sendToClient(ListSubscriptions.plainToolsChanged())
        }
    }
}

/// Resumes a continuation from whichever caller gets there first.
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Never>?

    init(_ continuation: CheckedContinuation<Void, Never>) { self.continuation = continuation }

    func resume() {
        lock.withLock {
            defer { continuation = nil }
            return continuation
        }?.resume()
    }
}
