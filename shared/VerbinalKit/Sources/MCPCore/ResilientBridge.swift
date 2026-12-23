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
/// app's restarts, and asks for again from where each had got to (tier 3).
///
/// It ends with its client (plan 52): when the client hangs up, when the
/// app closes it, or when its owner calls `stop` — the client gone.
public actor ResilientBridge {

    private let client: any MCPTransport
    private let connect: @Sendable () async -> (any MCPTransport)?
    private let manifest: ToolManifestCache
    private let configuration: Configuration
    private let log: @Sendable (String) -> Void

    private var app: (any MCPTransport)?
    /// Bumped per app connection so a late frame from a closed one is ignored.
    private var generation = 0
    /// The last generation whose link closed: an `attach` still under way looks here.
    private var lostGeneration = 0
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
    /// Told the app may be back while a look was under way: that look may have
    /// been too early, so the next does not wait.
    private var looksAgain = false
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
        first.cancel()
        await hangUp()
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
        if let waker { waker.resume() } else if app == nil { looksAgain = true }
    }

    /// A client that hung up ends the relay as `stop` does: an attach still under way drops its link.
    private func hangUp() async {
        if stopReason == nil { stopReason = "The client hung up." }
        reconnecting?.cancel()
        waker?.resume()
        abandonHandshake()
        beats.stopAll()
        let link = app
        app = nil
        generation += 1
        await link?.close()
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
            // A stream is forgotten, and its beat stops. The app, when there, is told.
            streams.cancel(id)
            beats.stop(id)
        }
        if let app {
            let gen = generation
            // Recorded before sending: the answer can arrive while `send` awaits.
            if let request, isRequest { pending[request.id] = request.method }
            do {
                try await app.send(frame)
                return
            } catch {
                log("app send failed: \(error)")
                // Answered while `send` was awaited (the app closed, or the relay stopped): never twice.
                var answered = false
                if let request, isRequest { answered = pending.removeValue(forKey: request.id) == nil }
                await appClosed(generation: gen)
                if answered { return }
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
                await reply(request.id, JSONValue.object(["resultType": .string("complete"), "events": events]),
                            modern: modern)
            } else {
                await send(.failure(id: request.id, error: JSONRPCErrorPayload(
                    code: JSONRPCErrorCode.serviceUnavailable, message: message)))
            }
        case "initialize":
            // The version the app will answer the replayed handshake with.
            let asked = request.params.flatMap { try? JSONDecoder().decode(InitializeParams.self, from: $0) }
            let version = MCPProtocol.negotiated(asked?.protocolVersion ?? "")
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
            await reply(request.id, JSONValue.object([:]), modern: modern)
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
        // A response is matched by its id: only one the bridge reads is decoded whole, so a large
        // result passes through unparsed a second time.
        if isResponse, object?["result"] != nil || object?["error"] != nil,
           let id = JSONRPCID(jsonObject: object?["id"]) {
            if let handshake, handshake.id == id,
               let response = try? JSONDecoder().decode(JSONRPCResponse.self, from: frame) {
                self.handshake = nil
                handshake.waiter.resume(returning: response)
                return
            }
            switch pending.removeValue(forKey: id) {
            case "tools/list"?:
                if let result = Self.result(of: frame),
                   let list = try? JSONDecoder().decode(ListToolsResult.self, from: result) {
                    manifest.save(list.tools)
                    toolsSeen = ToolsFingerprint.of(list.tools)
                }
            case EventsWire.list?:
                if let result = Self.result(of: frame),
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

    private static func result(of frame: Data) -> Data? {
        (try? JSONDecoder().decode(JSONRPCResponse.self, from: frame))?.result
    }

    private func appClosed(generation gen: Int) async {
        guard gen == generation else { return }
        lostGeneration = gen
        guard app != nil || handshake != nil else { return }
        log("app connection closed")
        let lost = app
        app = nil
        abandonHandshake()
        let closed = configuration.closedMessage
        await answerPending { method in "Verbinal closed before answering \(method). \(closed)" }
        // The streams stay: told the bridge lost Verbinal, as each asked, and beating until it is back.
        for frame in streams.appClosed() { await sendToClient(frame) }
        for (id, every) in streams.beating { startBeating(id, every: every) }
        startReconnecting()
        // One send failed, and it may still be open: Verbinal would count it as an assistant connected.
        await lost?.close()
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
        guard stopReason == nil else {
            await link.close()
            return false
        }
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
            await abandon(link, generation: gen)
            return false
        }
        if let initialize = clientInitialize, isUsable(gen) {
            guard await replay(initialize, over: link, generation: gen) else {
                await abandon(link, generation: gen)
                return false
            }
        }
        // The link may have closed, or the relay stopped, while that was awaited.
        guard isUsable(gen) else {
            await abandon(link, generation: gen)
            return false
        }
        app = link
        awaySince = nil
        log("attached to the app")
        // Each stream asked for again, from where it had got to; the app answers with its `active`.
        beats.stopAll()
        for request in streams.resubscriptions() {
            do { try await link.send(request) } catch {
                log("app send failed: \(error)")
                await appClosed(generation: gen)
                break
            }
        }
        // Lost again already: whoever is looking for the app goes on looking.
        guard app != nil else { return false }
        // Whether the client's tool list is the app's, the app decides from the introduction: it says
        // so when it is another (plan 96 tier 0).
        return true
    }

    private func isUsable(_ gen: Int) -> Bool {
        stopReason == nil && gen == generation && lostGeneration != gen
    }

    /// Drops a link `attach` gave up on: what it still sends is ignored.
    private func abandon(_ link: any MCPTransport, generation gen: Int) async {
        if gen == generation { generation += 1 }
        await link.close()
    }

    private func replay(_ initialize: JSONRPCRequest, over link: any MCPTransport, generation gen: Int) async -> Bool {
        let id = JSONRPCID.string("verbinal-bridge-handshake-\(gen)")
        let replayed = JSONRPCRequest(id: id, method: initialize.method, params: initialize.params)
        guard let bytes = try? JSONEncoder().encode(replayed) else { return false }
        let timeout = configuration.handshakeTimeout
        var timer: Task<Void, Never>?
        let response: JSONRPCResponse? = await withCheckedContinuation { waiter in
            handshake = (id, waiter)
            timer = Task { [weak self] in
                do { try await link.send(bytes) } catch {
                    await self?.abandonHandshake(id)
                    return
                }
                guard (try? await Task.sleep(for: timeout)) != nil else { return }
                await self?.abandonHandshake(id)
            }
        }
        timer?.cancel()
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
        if looksAgain { return looksAgain = false }
        let interval = Self.retryInterval(away: awaySince.map { ContinuousClock.now - $0 } ?? .zero, configuration)
        var timer: Task<Void, Never>?
        await withCheckedContinuation { (next: CheckedContinuation<Void, Never>) in
            let once = ResumeOnce(next)
            waker = once
            timer = Task { try? await Task.sleep(for: interval); once.resume() }
        }
        timer?.cancel()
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
        var timer: Task<Void, Never>?
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let once = ResumeOnce(continuation)
            Task { await task.value; once.resume() }
            timer = Task { try? await Task.sleep(for: limit); once.resume() }
        }
        timer?.cancel()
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
        do {
            await sendToClient(try JSONEncoder().encode(response))
        } catch {
            log("response not encoded: \(error)")
        }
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
            // Unless Verbinal came back while that was sent.
            if self.app == nil, let every = streams.beating.first(where: { $0.id == request.id })?.every {
                startBeating(request.id, every: every)
            }
            return
        }
        streams.relayed(request)
        let gen = generation
        do { try await app.send(frame) } catch {
            log("app send failed: \(error)")
            await appClosed(generation: gen)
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
        // Stopped while it was confirmed: it ends as the others did.
        guard stopReason == nil else { return await sendToClient(EventsWire.complete(request.id)) }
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
