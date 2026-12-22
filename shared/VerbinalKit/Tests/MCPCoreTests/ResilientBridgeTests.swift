// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import MCPCore

/// The bridge an assistant launches must keep its session alive across the
/// app being closed, starting, and quitting (Windows 1.4.1 parity).
final class ResilientBridgeTests: XCTestCase {

    // MARK: - Harness

    /// Collects every frame one end of a transport receives.
    private final class Inbox: @unchecked Sendable {
        private let lock = NSLock()
        private var frames: [[String: Any]] = []
        private var notJSON = 0

        init(_ transport: InMemoryTransport) {
            // A stream that ends in an error ends the inbox: nothing more arrives.
            _ = Task {
                for try await frame in transport.incoming {
                    if let object = (try? JSONSerialization.jsonObject(with: frame)) as? [String: Any] {
                        self.lock.withLock { self.frames.append(object) }
                    } else {
                        self.lock.withLock { self.notJSON += 1 }
                    }
                }
            }
        }

        /// Frames that arrived holding no JSON object.
        var unreadable: Int { lock.withLock { notJSON } }

        /// The first frame not yet taken that matches, waiting up to 2 s.
        func take(_ matches: @escaping ([String: Any]) -> Bool = { _ in true },
                  file: StaticString = #filePath, line: UInt = #line) async throws -> [String: Any] {
            for _ in 0..<200 {
                let hit: [String: Any]? = lock.withLock {
                    guard let i = frames.firstIndex(where: matches) else { return nil }
                    return frames.remove(at: i)
                }
                if let hit { return hit }
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTFail("no matching frame arrived", file: file, line: line)
            throw CancellationError()
        }

        var isEmpty: Bool { lock.withLock { frames.isEmpty } }

        /// The first frame not yet taken that matches, if one has arrived; no waiting.
        func poll(_ matches: ([String: Any]) -> Bool) -> [String: Any]? {
            lock.withLock {
                guard let i = frames.firstIndex(where: matches) else { return nil }
                return frames.remove(at: i)
            }
        }
    }

    /// Set once, read from any task.
    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        func set() { lock.withLock { value = true } }
        var isSet: Bool { lock.withLock { value } }
    }

    /// The app side of every connection the bridge makes.
    private final class FakeApp: @unchecked Sendable {
        private let lock = NSLock()
        private var running = false
        /// How long each attempt takes — a stalled container read.
        private var delay: Duration = .zero
        private(set) var attempts = 0
        private(set) var links: [(end: InMemoryTransport, inbox: Inbox)] = []

        func setRunning(_ value: Bool) { lock.withLock { running = value } }
        func setDelay(_ value: Duration) { lock.withLock { delay = value } }
        var attemptCount: Int { lock.withLock { attempts } }
        var latest: (end: InMemoryTransport, inbox: Inbox)? { lock.withLock { links.last } }
        var linkCount: Int { lock.withLock { links.count } }

        func connect() async -> (any MCPTransport)? {
            let wait = lock.withLock { delay }
            if wait > .zero { try? await Task.sleep(for: wait) }
            return lock.withLock {
                attempts += 1
                guard running else { return nil }
                let (bridgeEnd, appEnd) = InMemoryTransport.pair()
                links.append((appEnd, Inbox(appEnd)))
                return bridgeEnd
            }
        }
    }

    private let notRunning = "Verbinal is not running. Open it and turn on Allow external AI agents."
    /// The handshake says the app is closed, and how to start once it is running (plan 25 W).
    private var handshake: String { notRunning + " " + AgentSession.instructions }
    private var cacheURL: URL!

    override func setUp() {
        cacheURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("mcp-tools-\(UUID().uuidString).json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: cacheURL)
    }

    private func start(_ app: FakeApp, cached: [String] = []) -> (client: InMemoryTransport, inbox: Inbox, task: Task<Void, Never>) {
        let started = relay(app, cached: cached)
        return (started.client, started.inbox, started.task)
    }

    /// A running relay, its configuration as the tests' with `configure`'s changes.
    private func relay(_ app: FakeApp, cached: [String] = [],
                       configure: (inout ResilientBridge.Configuration) -> Void = { _ in })
        -> (bridge: ResilientBridge, client: InMemoryTransport, inbox: Inbox, task: Task<Void, Never>) {
        let cache = ToolManifestCache(url: cacheURL)
        cache.save(cached.map { ToolDefinitionWire(name: $0, description: $0, inputSchema: .object(["type": .string("object")])) })
        let (clientEnd, bridgeEnd) = InMemoryTransport.pair()
        var configuration = ResilientBridge.Configuration(
            serverName: "Verbinal", serverVersion: "1.4.0",
            notRunningMessage: notRunning, instructions: AgentSession.instructions,
            reconnectInterval: .milliseconds(20),
            firstConnectGrace: .milliseconds(50))
        configure(&configuration)
        let bridge = ResilientBridge(client: bridgeEnd, connect: { await app.connect() }, manifest: cache,
                                     configuration: configuration)
        let task = Task { await bridge.run() }
        return (bridge, clientEnd, Inbox(clientEnd), task)
    }

    /// Whether `task` ends within `limit`.
    private func ends(_ task: Task<Void, Never>, within limit: Duration = .seconds(2)) async -> Bool {
        let ended = Flag()
        Task { await task.value; ended.set() }
        let deadline = ContinuousClock.now + limit
        while !ended.isSet, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return ended.isSet
    }

    private func send(_ transport: InMemoryTransport, _ json: String) async throws {
        try await transport.send(Data(json.utf8))
    }

    private let initialize = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","clientInfo":{"name":"claude-code","version":"2.1"}}}"#
    private let initialized = #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#

    private func id(_ n: Int) -> ([String: Any]) -> Bool { { ($0["id"] as? Int) == n } }
    private func id(_ text: String) -> ([String: Any]) -> Bool { { ($0["id"] as? String) == text } }
    private func method(_ m: String) -> ([String: Any]) -> Bool { { ($0["method"] as? String) == m } }
    private func result(_ frame: [String: Any]) -> [String: Any] { frame["result"] as? [String: Any] ?? [:] }

    // MARK: - Tests

    func testWhileClosedItShakesHandsListsTheLastToolsAndExplainsEveryCall() async throws {
        let app = FakeApp()
        let (client, inbox, task) = start(app, cached: ["get_fits_view", "run_search"])
        defer { task.cancel() }

        try await send(client, initialize)
        let hello = result(try await inbox.take(id(1)))
        XCTAssertEqual((hello["serverInfo"] as? [String: Any])?["name"] as? String, "Verbinal")
        let tools = (hello["capabilities"] as? [String: Any])?["tools"] as? [String: Any]
        XCTAssertEqual(tools?["listChanged"] as? Bool, true, "list_changed must be honoured once the app appears")
        XCTAssertEqual(hello["protocolVersion"] as? String, "2025-06-18")

        try await send(client, #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)
        let listed = (result(try await inbox.take(id(2)))["tools"] as? [[String: Any]])?.compactMap { $0["name"] as? String }
        XCTAssertEqual(listed, ["get_fits_view", "run_search"])

        try await send(client, #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"run_search","arguments":{}}}"#)
        let call = result(try await inbox.take(id(3)))
        XCTAssertEqual(call["isError"] as? Bool, true, "a tool error the assistant reads, not a protocol error")
        let text = ((call["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
        XCTAssertEqual(text, notRunning)
    }

    /// Plan 96 E2: the bridge no longer announces a changed list on every
    /// reconnection, the same list included; the app says when it is another,
    /// and the bridge tells its client as the client's handshake does.
    func testWhenTheAppStartsItReplaysTheHandshakeAndPassesOnTheAppsToolListNotice() async throws {
        let app = FakeApp()
        let (client, inbox, task) = start(app)
        defer { task.cancel() }
        try await send(client, initialize)
        _ = try await inbox.take(id(1))
        try await send(client, initialized)

        app.setRunning(true)
        let first = await waitForLink(app)
        var link = try XCTUnwrap(first)
        let replay = try await link.inbox.take(method("initialize"))
        let replayID = try XCTUnwrap(replay["id"] as? String)
        XCTAssertEqual(((replay["params"] as? [String: Any])?["clientInfo"] as? [String: Any])?["name"] as? String,
                       "claude-code", "the app sees the assistant's own handshake")
        try await send(link.end, #"{"jsonrpc":"2.0","id":"\#(replayID)","result":{"protocolVersion":"2025-06-18","capabilities":{},"serverInfo":{"name":"Verbinal","version":"1.4.0"}}}"#)
        _ = try await link.inbox.take(method("notifications/initialized"))
        try await waitUntilRelaying(client, inbox, link)
        link = try XCTUnwrap(app.latest)

        // The app's list is another: the client, on the older handshake, is told plainly.
        try await send(link.end, #"{"jsonrpc":"2.0","method":"notifications/tools/list_changed","params":{"_meta":{"com.codebg.verbinal/tools":"0f"}}}"#)
        let notice = try await inbox.take(method("notifications/tools/list_changed"))
        XCTAssertNil(notice["params"], "the app's fingerprint is the bridge's: the client gets the plain notice")

        // Relaying now; a tools/list answer refreshes the cache.
        try await send(client, #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)
        _ = try await link.inbox.take(id(2))
        try await send(link.end, #"{"jsonrpc":"2.0","id":2,"result":{"tools":[{"name":"describe_app","description":"d","inputSchema":{"type":"object"}}]}}"#)
        let listed = (result(try await inbox.take(id(2)))["tools"] as? [[String: Any]])?.first?["name"] as? String
        XCTAssertEqual(listed, "describe_app")
        XCTAssertEqual(ToolManifestCache(url: cacheURL).load().map(\.name), ["describe_app"])
    }

    /// Plan 95 D28: an empty line from the client is a keep-alive, no
    /// message. The bridge passed it on, and the app dropped it as a
    /// malformed frame, one log line each.
    func testAnEmptyLineFromTheClientNeverReachesTheApp() async throws {
        let app = FakeApp()
        let (client, inbox, task) = start(app)
        defer { task.cancel() }
        try await send(client, initialize)
        _ = try await inbox.take(id(1))
        try await send(client, initialized)
        app.setRunning(true)
        let first = await waitForLink(app)
        let link = try XCTUnwrap(first)
        let replay = try await link.inbox.take(method("initialize"))
        let replayID = try XCTUnwrap(replay["id"] as? String)
        try await send(link.end, #"{"jsonrpc":"2.0","id":"\#(replayID)","result":{"protocolVersion":"2025-06-18","capabilities":{},"serverInfo":{"name":"Verbinal","version":"1.4.0"}}}"#)
        _ = try await link.inbox.take(method("notifications/initialized"))
        try await waitUntilRelaying(client, inbox, link)

        try await client.send(Data())
        try await client.send(Data(" \r".utf8))
        try await send(client, #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)
        let relayed = try XCTUnwrap(app.latest)
        _ = try await relayed.inbox.take(id(2))
        XCTAssertEqual(relayed.inbox.unreadable, 0, "an empty line is no message: the app never sees it")
    }

    func testTheAppQuittingMidCallAnswersTheCallThenExplainsLaterOnes() async throws {
        let app = FakeApp()
        app.setRunning(true)
        let (client, inbox, task) = start(app)
        defer { task.cancel() }
        let first = await waitForLink(app)
        let link = try XCTUnwrap(first)

        try await send(client, initialize)
        _ = try await link.inbox.take(id(1))
        try await send(link.end, #"{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":"2025-06-18","capabilities":{},"serverInfo":{"name":"Verbinal","version":"1.4.0"}}}"#)
        _ = try await inbox.take(id(1))

        try await send(client, #"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"download_observation"}}"#)
        _ = try await link.inbox.take(id(5))
        app.setRunning(false)
        await link.end.close()

        let orphan = try await inbox.take(id(5))
        let error = try XCTUnwrap(orphan["error"] as? [String: Any])
        XCTAssertTrue((error["message"] as? String ?? "").contains("closed before answering tools/call"))

        try await send(client, #"{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"run_search"}}"#)
        let later = try await inbox.take(id(6))
        XCTAssertEqual(result(later)["isError"] as? Bool, true)
    }

    /// Plan 52 A5: a refused relay stops, rather than ask the person again.
    func testARefusedAssistantStopsWithoutAskingAgain() async throws {
        let app = FakeApp()
        let (client, inbox, task) = start(app)
        defer { task.cancel() }
        try await send(client, initialize)
        _ = try await inbox.take(id(1))

        app.setRunning(true)
        let first = await waitForLink(app)
        let link = try XCTUnwrap(first)
        let replay = try await link.inbox.take(method("initialize"))
        let replayID = try XCTUnwrap(replay["id"] as? String)
        try await send(link.end, #"{"jsonrpc":"2.0","id":"\#(replayID)","error":{"code":\#(JSONRPCErrorCode.sessionNotApproved),"message":"Client not approved by user."}}"#)

        let ended = await ends(task)
        XCTAssertTrue(ended, "the relay ends, and its client sees its server go")
        let attempts = app.attemptCount
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(app.attemptCount, attempts, "a refused assistant must not re-prompt the user")
    }

    // MARK: - Plan 52: a relay ends with its client

    /// A4: the app closing a relay answers what the app held with its words, and ends the relay.
    func testTheAppClosingTheRelayAnswersWhatItHeldAndEndsIt() async throws {
        let app = FakeApp()
        app.setRunning(true)
        let (client, inbox, task) = start(app)
        defer { task.cancel() }
        let first = await waitForLink(app)
        let link = try XCTUnwrap(first)
        try await send(client, initialize)
        _ = try await link.inbox.take(id(1))
        try await send(link.end, #"{"jsonrpc":"2.0","id":1,"result":{}}"#)
        _ = try await inbox.take(id(1))
        try await send(client, #"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"run_search"}}"#)
        _ = try await link.inbox.take(id(5))

        try await link.end.send(AgentSession.relayClose(reason: "You closed this assistant in Verbinal."))
        let held = try await inbox.take(id(5))
        XCTAssertEqual((held["error"] as? [String: Any])?["message"] as? String, "You closed this assistant in Verbinal.")
        let ended = await ends(task)
        XCTAssertTrue(ended)
        XCTAssertTrue(inbox.isEmpty, "the close itself is the relay's, never the assistant's")
    }

    /// A1: its owner stops it — the client gone — and it ends, the app away or not.
    func testStoppingEndsTheRelayEvenWhileTheAppIsAway() async throws {
        let app = FakeApp()
        let started = relay(app)
        defer { started.task.cancel() }
        try await send(started.client, initialize)
        _ = try await started.inbox.take(id(1))
        await started.bridge.stop("The assistant's client has quit.")
        let ended = await ends(started.task)
        XCTAssertTrue(ended)
        let attempts = app.attemptCount
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(app.attemptCount, attempts, "a stopped relay looks for the app no more")
    }

    /// A6: each connection says who the relay is, beside its secret.
    func testTheIntroductionSaysWhoTheRelayIs() async throws {
        let who = RelayIdentity(pid: 4242, started: Date(timeIntervalSince1970: 1_800_000_000), parentPID: 4241,
                                parentName: "claude", version: "1.4.2", build: "19",
                                executable: "/Applications/Verbinal.app/Contents/MacOS/Verbinal")
        let app = FakeApp()
        app.setRunning(true)
        let started = relay(app) { $0.identity = who }
        defer { started.task.cancel() }
        let first = await waitForLink(app)
        let link = try XCTUnwrap(first)
        let introduction = try await link.inbox.take(method(AgentSession.relayNotification))
        XCTAssertEqual(AgentSession.relayIdentity(introduction: introduction["params"] as? [String: Any]), who)
        XCTAssertNotNil(AgentSession.relayFingerprint(introduction: introduction["params"] as? [String: Any]))
        XCTAssertNil(AgentSession.relayIdentity(introduction: ["secret": AgentSession.newRelaySecret()]), "an older relay says nothing")
    }

    /// A2: often while the app has just gone, then patiently.
    func testItLooksLessOftenOnceTheAppHasBeenAwayAWhile() {
        let configuration = ResilientBridge.Configuration(serverName: "V", serverVersion: "1", notRunningMessage: "")
        XCTAssertEqual(ResilientBridge.retryInterval(away: .seconds(5), configuration), .seconds(2))
        XCTAssertEqual(ResilientBridge.retryInterval(away: .seconds(59), configuration), .seconds(2))
        XCTAssertEqual(ResilientBridge.retryInterval(away: .seconds(60), configuration), .seconds(30))
        XCTAssertEqual(ResilientBridge.retryInterval(away: .seconds(3600), configuration), .seconds(30))
    }

    /// A2: told the app may be back, a patient relay looks at once.
    func testAWaitingRelayLooksAtOnceWhenWoken() async throws {
        let app = FakeApp()
        let started = relay(app) {
            $0.patience = .zero
            $0.patientReconnectInterval = .seconds(60)
        }
        defer { started.task.cancel() }
        try await send(started.client, initialize)
        _ = try await started.inbox.take(id(1))
        try await Task.sleep(for: .milliseconds(100))
        let attempts = app.attemptCount
        app.setRunning(true)
        await started.bridge.appMayBeBack()
        let link = await waitForLink(app)
        XCTAssertNotNil(link, "found without waiting the minute")
        XCTAssertEqual(app.attemptCount, attempts + 1)
    }

    /// A first attempt stuck longer than the grace must not hold the
    /// handshake; when it does connect, the handshake is replayed.
    func testAStalledFirstConnectDoesNotHoldTheHandshake() async throws {
        let app = FakeApp()
        app.setRunning(true)
        app.setDelay(.milliseconds(400))
        let (client, inbox, task) = start(app)
        defer { task.cancel() }

        try await send(client, initialize)
        let hello = try await inbox.take(id(1))
        XCTAssertEqual(result(hello)["instructions"] as? String, handshake, "answered by the bridge, in time")

        let late = await waitForLink(app)
        let link = try XCTUnwrap(late)
        let replay = try await link.inbox.take(method("initialize"))
        let replayID = try XCTUnwrap(replay["id"] as? String)
        try await send(link.end, #"{"jsonrpc":"2.0","id":"\#(replayID)","result":{"protocolVersion":"2025-06-18","capabilities":{},"serverInfo":{"name":"Verbinal","version":"1.4.0"}}}"#)
        try await waitUntilRelaying(client, inbox, link)
    }

    /// Waits until the bridge relays to `link`: a ping from the client reaches the app, which answers it.
    /// While the bridge is still attaching, it answers the ping itself.
    private func waitUntilRelaying(_ client: InMemoryTransport, _ inbox: Inbox,
                                   _ link: (end: InMemoryTransport, inbox: Inbox),
                                   file: StaticString = #filePath, line: UInt = #line) async throws {
        for n in 0..<100 {
            let ping = "relaying-\(n)"
            try await send(client, #"{"jsonrpc":"2.0","id":"\#(ping)","method":"ping"}"#)
            for _ in 0..<50 {
                if link.inbox.poll(id(ping)) != nil {
                    try await send(link.end, #"{"jsonrpc":"2.0","id":"\#(ping)","result":{}}"#)
                    _ = try await inbox.take(id(ping))
                    return
                }
                if inbox.poll(id(ping)) != nil { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("the bridge never relayed to the app", file: file, line: line)
        throw CancellationError()
    }

    private func waitForLink(_ app: FakeApp, after earlier: Int = 0) async -> (end: InMemoryTransport, inbox: Inbox)? {
        for _ in 0..<200 {
            if app.linkCount > earlier, let link = app.latest { return link }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }

    // MARK: - Every MCP version (plan 25 V)

    private let modernMeta = #""_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientInfo":{"name":"future","version":"9"}}"#

    func testWhileClosedAModernClientIsAnsweredInItsOwnShape() async throws {
        let app = FakeApp()
        let (client, inbox, task) = start(app, cached: ["run_search"])
        defer { task.cancel() }

        try await send(client, #"{"jsonrpc":"2.0","id":1,"method":"server/discover","params":{"# + modernMeta + "}}")
        let discovered = result(try await inbox.take(id(1)))
        XCTAssertEqual(discovered["resultType"] as? String, "complete")
        XCTAssertEqual((discovered["supportedVersions"] as? [String])?.first, "2026-07-28")
        XCTAssertEqual(discovered["instructions"] as? String, handshake, "how to start, once it is running")
        let tools = (discovered["capabilities"] as? [String: Any])?["tools"] as? [String: Any]
        XCTAssertEqual(tools?["listChanged"] as? Bool, true, "it may listen for the list before Verbinal starts (plan 96)")

        try await send(client, #"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{"# + modernMeta + "}}")
        let listed = result(try await inbox.take(id(2)))
        XCTAssertEqual(listed["resultType"] as? String, "complete")
        XCTAssertNotNil(listed["ttlMs"])
        XCTAssertEqual((listed["tools"] as? [[String: Any]])?.first?["name"] as? String, "run_search")

        try await send(client, #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"run_search","arguments":{},"# + modernMeta + "}}")
        let called = result(try await inbox.take(id(3)))
        XCTAssertEqual(called["isError"] as? Bool, true)
        XCTAssertEqual(called["resultType"] as? String, "complete")

        try await send(client, #"{"jsonrpc":"2.0","id":4,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"1900-01-01"}}}"#)
        let refused = try await inbox.take(id(4))
        XCTAssertEqual((refused["error"] as? [String: Any])?["code"] as? Int, -32022)

        // A subscription, which the bridge answers itself, too (plan 96).
        try await send(client, #"{"jsonrpc":"2.0","id":5,"method":"subscriptions/listen","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"1900-01-01"},"notifications":{"toolsListChanged":true}}}"#)
        let notListening = try await inbox.take(id(5))
        XCTAssertEqual((notListening["error"] as? [String: Any])?["code"] as? Int, -32022)
        XCTAssertNil(inbox.poll(method(ListSubscriptions.acknowledged)), "nothing confirmed")
    }

    /// A modern client has no handshake to replay: its requests, and its
    /// cancellations, go straight to the app.
    func testAModernClientsRequestsAndCancellationsReachTheApp() async throws {
        let app = FakeApp()
        app.setRunning(true)
        let (client, _, task) = start(app)
        defer { task.cancel() }
        for _ in 0..<100 where app.latest == nil { try await Task.sleep(for: .milliseconds(10)) }
        let appSide = try XCTUnwrap(app.latest)

        try await send(client, #"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"run_search","arguments":{},"# + modernMeta + "}}")
        _ = try await appSide.inbox.take(id(7))
        try await send(client, #"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":7}}"#)
        _ = try await appSide.inbox.take(method("notifications/cancelled"))
        _ = try await appSide.inbox.take(method(AgentSession.relayNotification))
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(appSide.inbox.isEmpty, "no handshake was replayed: there was none")
    }

    /// Plan 34 S: each connection to the app starts with the relay's
    /// introduction, the same secret every time, before the replayed
    /// handshake — so the app continues the assistant's session.
    func testEveryConnectionIntroducesTheRelayWithOneSecretBeforeTheHandshake() async throws {
        let app = FakeApp()
        let (client, inbox, task) = start(app)
        defer { task.cancel() }
        try await send(client, initialize)
        _ = try await inbox.take(id(1))

        var secrets: [String] = []
        for _ in 0..<2 {
            app.setRunning(true)
            let found = await waitForLink(app, after: secrets.count)
            let link = try XCTUnwrap(found)
            let first = try await link.inbox.take()
            XCTAssertEqual(first["method"] as? String, AgentSession.relayNotification, "the introduction comes first")
            XCTAssertNil(first["id"], "a notification: nothing answers it")
            let secret = try XCTUnwrap((first["params"] as? [String: Any])?["secret"] as? String)
            XCTAssertNotNil(AgentSession.relayFingerprint(introduction: first["params"] as? [String: Any]))
            XCTAssertTrue(AgentSession.relayListens(introduction: first["params"] as? [String: Any]),
                          "the relay holds its client's subscriptions (plan 96)")
            secrets.append(secret)
            let replay = try await link.inbox.take(method("initialize"))
            let replayID = try XCTUnwrap(replay["id"] as? String)
            try await send(link.end, #"{"jsonrpc":"2.0","id":"\#(replayID)","result":{"protocolVersion":"2025-06-18","capabilities":{},"serverInfo":{"name":"Verbinal","version":"1.4.1"}}}"#)
            try await waitUntilRelaying(client, inbox, link)
            // Verbinal quits.
            app.setRunning(false)
            await link.end.close()
            try await Task.sleep(for: .milliseconds(60))
        }
        XCTAssertEqual(secrets[0], secrets[1], "one relay, one secret")
        XCTAssertNotEqual(AgentSession.newRelaySecret(), secrets[0], "another relay has another")
    }

    /// Plan 36 2.5: when the relay knows why the app cannot be reached, a
    /// call is told that, rather than to turn on a switch that is on.
    func testACallIsToldWhyTheAppCannotBeReached() async throws {
        let app = FakeApp()
        let cache = ToolManifestCache(url: cacheURL)
        cache.save([ToolDefinitionWire(name: "run_search", description: "", inputSchema: .object(["type": .string("object")]))])
        let (clientEnd, bridgeEnd) = InMemoryTransport.pair()
        let bridge = ResilientBridge(client: bridgeEnd, connect: { await app.connect() }, manifest: cache,
                                     configuration: .init(serverName: "Verbinal", serverVersion: "1.4.1",
                                                          notRunningMessage: notRunning,
                                                          whyClosed: { "The server it last named has quit." },
                                                          reconnectInterval: .milliseconds(20),
                                                          firstConnectGrace: .milliseconds(50)))
        let task = Task { await bridge.run() }
        defer { task.cancel() }
        let inbox = Inbox(clientEnd)
        try await send(clientEnd, initialize)
        _ = try await inbox.take(id(1))
        try await send(clientEnd, #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"run_search","arguments":{}}}"#)
        let call = result(try await inbox.take(id(2)))
        let text = ((call["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
        XCTAssertEqual(text, "The server it last named has quit.")
    }

    // MARK: - A link lost, or a relay ended, while it connects

    /// One connection to the app, scripted: what a send does, and when the app hangs up.
    private final class ScriptedLink: MCPTransport, @unchecked Sendable {
        let incoming: AsyncThrowingStream<Data, Error>
        private let inbound: AsyncThrowingStream<Data, Error>.Continuation
        private let lock = NSLock()
        private var wasClosed = false
        private let onSend: @Sendable (Data, ScriptedLink) async throws -> Void

        init(onSend: @escaping @Sendable (Data, ScriptedLink) async throws -> Void = { _, _ in }) {
            self.onSend = onSend
            (incoming, inbound) = AsyncThrowingStream.makeStream()
        }

        var isClosed: Bool { lock.withLock { wasClosed } }
        func hangUp() { inbound.finish() }
        func send(_ payload: Data) async throws { try await onSend(payload, self) }

        func close() async {
            lock.withLock { wasClosed = true }
            inbound.finish()
        }
    }

    private func relay(to link: ScriptedLink, after delay: Duration = .zero)
        -> (bridge: ResilientBridge, client: InMemoryTransport, inbox: Inbox, task: Task<Void, Never>) {
        let (clientEnd, bridgeEnd) = InMemoryTransport.pair()
        let once = Flag()
        let bridge = ResilientBridge(
            client: bridgeEnd,
            connect: {
                guard !once.isSet else { return nil }
                once.set()
                // Not cut short when the relay ends: a connect under way goes on.
                if delay > .zero { await Task.detached { try? await Task.sleep(for: delay) }.value }
                return link
            },
            manifest: ToolManifestCache(url: cacheURL),
            configuration: .init(serverName: "Verbinal", serverVersion: "1.4.4", notRunningMessage: notRunning,
                                 reconnectInterval: .milliseconds(20), firstConnectGrace: .milliseconds(20)))
        let task = Task { await bridge.run() }
        return (bridge, clientEnd, Inbox(clientEnd), task)
    }

    private let call = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"run_search","arguments":{}}}"#

    func testAnAppThatHangsUpWhileTheRelayAttachesIsNotTakenForAttached() async throws {
        let link = ScriptedLink { _, link in
            link.hangUp()
            try await Task.sleep(for: .milliseconds(100))
        }
        let (_, client, inbox, task) = relay(to: link)
        defer { task.cancel() }
        try await Task.sleep(for: .milliseconds(300))
        try await send(client, call)
        let answer = result(try await inbox.take(id(1)))
        XCTAssertEqual(answer["isError"] as? Bool, true, "answered as closed, not sent down a dead link")
        XCTAssertTrue(link.isClosed)
    }

    func testARequestAnsweredWhileItsSendFailsIsNotAnsweredTwice() async throws {
        let link = ScriptedLink { frame, link in
            guard String(decoding: frame, as: UTF8.self).contains("run_search") else { return }
            link.hangUp()
            try await Task.sleep(for: .milliseconds(100))
            throw MCPTransportError.closed
        }
        let (_, client, inbox, task) = relay(to: link)
        defer { task.cancel() }
        try await Task.sleep(for: .milliseconds(100))
        try await send(client, call)
        _ = try await inbox.take(id(1))
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(inbox.poll(id(1)), "one request, one answer")
    }

    func testARelayEndedWhileItConnectsDropsTheLink() async throws {
        for byStop in [true, false] {
            let link = ScriptedLink()
            let (bridge, client, _, task) = relay(to: link, after: .milliseconds(200))
            try await Task.sleep(for: .milliseconds(60))
            if byStop { await bridge.stop("closed by the person") } else { await client.close() }
            let finished = await ends(task)
            XCTAssertTrue(finished)
            try await Task.sleep(for: .milliseconds(300))
            XCTAssertTrue(link.isClosed, byStop ? "stopped" : "the client hung up")
        }
    }

    /// The closed bridge agrees to the version the app will agree to, and answers a modern request in its shape.
    func testWhileClosedItAnswersAsTheAppWould() async throws {
        let app = FakeApp()
        let (client, inbox, task) = start(app)
        defer { task.cancel() }
        try await send(client, #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"1999-01-01"}}"#)
        let hello = result(try await inbox.take(id(1)))
        XCTAssertEqual(hello["protocolVersion"] as? String, MCPProtocol.legacy[0])
        try await send(client, #"{"jsonrpc":"2.0","id":2,"method":"ping","params":{"# + modernMeta + "}}")
        let pong = result(try await inbox.take(id(2)))
        XCTAssertEqual(pong["resultType"] as? String, "complete")
        XCTAssertNotNil((pong["_meta"] as? [String: Any])?[MCPProtocol.Meta.serverInfo])
    }

    func testAnEndWhoseOtherEndIsGoneSaysSo() async throws {
        var ends: (InMemoryTransport, InMemoryTransport)? = InMemoryTransport.pair()
        let kept = try XCTUnwrap(ends).0
        ends = nil
        do {
            try await kept.send(Data("{}".utf8))
            XCTFail("nobody to receive it")
        } catch {
            XCTAssertEqual(error as? MCPTransportError, .closed)
        }
    }

    func testOnlyASecretOfTheRelaysShapeHasAFingerprint() {
        let secret = AgentSession.newRelaySecret()
        let fingerprint = AgentSession.relayFingerprint(introduction: ["secret": secret])
        XCTAssertEqual(fingerprint?.count, 64)
        XCTAssertFalse(fingerprint?.contains(secret) ?? true, "the app keeps a hash, not the secret")
        XCTAssertEqual(AgentSession.relayFingerprint(introduction: ["secret": secret]), fingerprint, "the same secret, the same fingerprint")
        XCTAssertNil(AgentSession.relayFingerprint(introduction: ["secret": "short"]))
        XCTAssertNil(AgentSession.relayFingerprint(introduction: ["secret": String(repeating: "/", count: 43)]))
        XCTAssertNil(AgentSession.relayFingerprint(introduction: nil))
    }
}
