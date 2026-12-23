// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import MCPCore

/// What the bridge's tests share: the app as the bridge reaches it, what each end receives, and a
/// base class that hangs up every relay a test started and removes its cache files.

/// Collects every frame one end of a transport receives.
final class BridgeInbox: @unchecked Sendable {
    private let lock = NSLock()
    private var frames: [[String: Any]] = []
    private var notJSON = 0
    private var ended = false
    private var reader: Task<Void, Error>?

    init(_ transport: InMemoryTransport) {
        // A stream that ends in an error ends the inbox: nothing more arrives.
        reader = Task { [weak self] in
            defer { self?.end() }
            for try await frame in transport.incoming { self?.add(frame) }
        }
    }

    deinit { reader?.cancel() }

    private func add(_ frame: Data) {
        let object = (try? JSONSerialization.jsonObject(with: frame)) as? [String: Any]
        lock.withLock {
            if let object { frames.append(object) } else { notJSON += 1 }
        }
    }

    private func end() { lock.withLock { ended = true } }

    /// The other end hung up: nothing more arrives.
    var hasEnded: Bool { lock.withLock { ended } }

    /// Frames that arrived holding no JSON object.
    var unreadable: Int { lock.withLock { notJSON } }

    /// The first frame not yet taken that matches, waiting up to 5 s.
    func take(_ matches: @escaping ([String: Any]) -> Bool = { _ in true },
              file: StaticString = #filePath, line: UInt = #line) async throws -> [String: Any] {
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            if let hit = poll(matches) { return hit }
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

    /// Takes every frame that matches now: how many there were.
    func takeAll(_ matches: ([String: Any]) -> Bool) -> Int {
        lock.withLock {
            let count = frames.filter(matches).count
            frames.removeAll(where: matches)
            return count
        }
    }

    /// Whether a frame that matches has arrived after waiting `milliseconds`: for what must not come.
    func arrived(_ matches: @escaping ([String: Any]) -> Bool, waiting milliseconds: Int) async throws -> Bool {
        try await Task.sleep(for: .milliseconds(milliseconds))
        return lock.withLock { frames.contains(where: matches) }
    }
}

/// Set once, read from any task.
final class BridgeFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}

/// The app side of every connection the bridge makes, to answer by hand.
final class BridgeFakeApp: @unchecked Sendable {
    typealias Link = (end: InMemoryTransport, inbox: BridgeInbox)

    private let lock = NSLock()
    private var running = false
    /// While held, each attempt waits here: a stalled container read.
    private var held = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var attempts = 0
    private var links: [Link] = []

    func setRunning(_ value: Bool) { lock.withLock { running = value } }
    func hold() { lock.withLock { held = true } }
    var attemptCount: Int { lock.withLock { attempts } }
    var latest: Link? { lock.withLock { links.last } }
    var linkCount: Int { lock.withLock { links.count } }

    func release() {
        let resume = lock.withLock {
            defer { waiting = [] }
            held = false
            return waiting
        }
        resume.forEach { $0.resume() }
    }

    func connect() async -> (any MCPTransport)? {
        await withCheckedContinuation { (next: CheckedContinuation<Void, Never>) in
            let now = lock.withLock {
                if held { waiting.append(next) }
                return !held
            }
            if now { next.resume() }
        }
        return lock.withLock {
            attempts += 1
            guard running else { return nil }
            let (bridgeEnd, appEnd) = InMemoryTransport.pair()
            links.append((appEnd, BridgeInbox(appEnd)))
            return bridgeEnd
        }
    }

    /// Waits for the bridge to have reached it more than `earlier` times: the newest link.
    func link(after earlier: Int = 0, file: StaticString = #filePath, line: UInt = #line) async throws -> Link {
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            if let link = lock.withLock({ links.count > earlier ? links.last : nil }) { return link }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("the bridge never connected", file: file, line: line)
        throw CancellationError()
    }
}

class BridgeTestCase: XCTestCase {
    private(set) var cacheURL: URL!

    override func setUp() {
        super.setUp()
        cacheURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("mcp-tools-\(UUID().uuidString).json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: cacheURL)
        try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()
            .appendingPathComponent(cacheURL.deletingPathExtension().lastPathComponent + "-events.json"))
        super.tearDown()
    }

    /// Hangs up `client` when the test ends, and waits for its relay to end: cancelling the task that
    /// runs a bridge does not stop it, and it would go on looking for the app.
    func hangUpAtEnd(_ client: InMemoryTransport, _ task: Task<Void, Never>) {
        addTeardownBlock {
            await client.close()
            let ended = await self.ends(task)
            XCTAssertTrue(ended, "a relay ends when its client hangs up")
        }
    }

    /// Whether `task` ends within `limit`.
    @nonobjc func ends(_ task: Task<Void, Never>, within limit: Duration = .seconds(5)) async -> Bool {
        let ended = BridgeFlag()
        Task { await task.value; ended.set() }
        let deadline = ContinuousClock.now + limit
        while !ended.isSet, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return ended.isSet
    }

    func send(_ transport: InMemoryTransport, _ json: String) async throws {
        try await transport.send(Data(json.utf8))
    }

    @nonobjc func id(_ n: Int) -> ([String: Any]) -> Bool { { ($0["id"] as? Int) == n } }
    @nonobjc func id(_ text: String) -> ([String: Any]) -> Bool { { ($0["id"] as? String) == text } }
    @nonobjc func method(_ name: String) -> ([String: Any]) -> Bool { { ($0["method"] as? String) == name } }
}
