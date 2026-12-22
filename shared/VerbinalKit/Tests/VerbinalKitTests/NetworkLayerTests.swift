// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

@testable import VerbinalKit
import XCTest

/// Where the token goes, what a transfer leaves behind and what it tells;
/// the registry's documents, and a service's availability.
final class NetworkLayerTests: XCTestCase {
    private var client: NetworkClient!
    private var ledger: RequestLedger!
    private let file = "https://ws-uv.canfar.net/arc/files/home/u/a.fits"

    override func setUp() {
        ledger = RequestLedger()
        client = NetworkClient(session: LayerStub.session(), ledger: ledger)
        LayerStub.reset()
    }

    // MARK: - The token

    func testTheTokenIsNotSentInTheClear() async throws {
        await client.configure(token: "secret", trustedAuthHostSuffixes: ["canfar.net", "localhost"])
        for (url, sent) in [("https://ws-uv.canfar.net/x", true), ("HTTPS://ws-uv.canfar.net/x", true),
                            ("http://ws-uv.canfar.net/x", false), ("https://example.com/x", false),
                            ("http://localhost:8080/x", true)] {
            _ = try await client.get(url)
            XCTAssertEqual(LayerStub.seen.last?.value(forHTTPHeaderField: "Authorization") != nil, sent, url)
        }
    }

    func testAPartnerArchives401DoesNotAskAboutTheSignIn() async {
        let asked = Count()
        await client.setUnauthorizedHandler { _ in asked.add(); return true }
        LayerStub.status = 401
        for url in ["https://archive.eso.org/data/x", "http://ws-uv.canfar.net/x"] {
            do {
                _ = try await client.get(url)
                XCTFail("it is refused")
            } catch {}
            do {
                _ = try await client.downloadFile(url)
                XCTFail("it is refused")
            } catch {}
        }
        XCTAssertEqual(asked.value, 0)
        XCTAssertEqual(LayerStub.seen.count, 4, "each asked once")
        _ = try? await client.get("https://ws-uv.canfar.net/x")
        XCTAssertEqual(asked.value, 2, "CANFAR's own is asked about, twice at most")
    }

    // MARK: - Transfers

    func testADownloadCancelledBeforeItStartsDoesNotRun() async {
        let task = Task { [client, file] in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await client!.downloadFile(file, onProgress: { _, _ in })
        }
        do {
            _ = try await task.value
            XCTFail("it was cancelled")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
    }

    func testARefusedDownloadLeavesNoFile() async throws {
        func downloads() throws -> Set<String> {
            Set(try FileManager.default.contentsOfDirectory(atPath: NSTemporaryDirectory()).filter { $0.hasPrefix("verbinal-dl-") })
        }
        let before = try downloads()
        LayerStub.status = 404
        LayerStub.body = Data(repeating: UInt8(ascii: "a"), count: 100_000)
        do {
            _ = try await client.downloadFile(file, onProgress: { _, _ in })
            XCTFail("a 404 is an error")
        } catch let NetworkError.httpError(status, body) {
            XCTAssertEqual(status, 404)
            XCTAssertEqual(body.count, 2048, "the start of the body, not all of it")
        }
        XCTAssertEqual(try downloads(), before)
    }

    func testAnErrorKeepsOnlyTheStartOfItsBody() async {
        LayerStub.status = 500
        LayerStub.body = Data(repeating: UInt8(ascii: "a"), count: 100_000)
        do {
            _ = try await client.get(file)
            XCTFail("a 500 is an error")
        } catch let NetworkError.httpError(_, body) {
            XCTAssertEqual(body.count, 2048)
        } catch {
            XCTFail("\(error)")
        }
    }

    func testADownloadWithProgressGoesAsTheSessionIsSetUp() async throws {
        let configured = NetworkClient(session: LayerStub.session(headers: ["X-Site": "1"]), ledger: ledger)
        let (location, _) = try await configured.downloadFile(file, onProgress: { _, _ in })
        try? FileManager.default.removeItem(at: location)
        XCTAssertEqual(LayerStub.seen.last?.value(forHTTPHeaderField: "X-Site"), "1")
    }

    func testAnUploadAndADownloadTellOfAServiceThatIsNotThere() async throws {
        let told = Count()
        let heard = expectation(description: "told")
        heard.expectedFulfillmentCount = 2
        await client.setServiceTroubleHandler { _ in
            told.add()
            heard.fulfill()
        }
        LayerStub.status = 503
        let local = FileManager.default.temporaryDirectory.appendingPathComponent("layer-\(UUID().uuidString)")
        try Data("x".utf8).write(to: local)
        defer { try? FileManager.default.removeItem(at: local) }
        _ = try? await client.putFile(file, fileURL: local, contentType: "text/plain")
        _ = try? await client.downloadFile(file)
        await fulfillment(of: [heard], timeout: 5)
        XCTAssertEqual(told.value, 2)
    }

    func testAFormValuesSemicolonIsEncoded() async throws {
        _ = try await client.post(file, formPairs: [("env", "A=1;B=2")])
        let request = try XCTUnwrap(LayerStub.seen.last)
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read <= 0 { break }
                body.append(buffer, count: read)
            }
        }
        XCTAssertEqual(String(decoding: body, as: UTF8.self), "env=A%3D1%3BB%3D2")
    }

    func testTextWithAStrayByteIsNotEmpty() async throws {
        LayerStub.body = Data("line one\n".utf8) + Data([0xFF]) + Data("\nline two".utf8)
        let text = try await client.getText(file)
        XCTAssertTrue(text.hasPrefix("line one") && text.hasSuffix("line two"), text)
    }

    // MARK: - The registry

    func testResourceCapsWithWindowsLineEndings() {
        let map = RegistryClient.parseResourceCaps("# map\r\nivo://a = https://a.example/capabilities\r\nivo://b = https://b.example/capabilities\r\n")
        XCTAssertEqual(map, ["ivo://a": "https://a.example/capabilities", "ivo://b": "https://b.example/capabilities"])
    }

    func testCapabilitiesCutShortGiveNone() {
        let cut = #"<capabilities><capability standardID="s"><interface><accessURL>https://a</accessURL></interface></capability><capability"#
        XCTAssertEqual(RegistryClient.parseCapabilities(Data(cut.utf8)), [])
    }

    func testAnEmptyCapabilityDoesNotHideTheNextOfItsName() {
        let capabilities = [RegistryClient.Capability(standardID: "s", accessURLs: []),
                            RegistryClient.Capability(standardID: "s", accessURLs: ["https://a"])]
        XCTAssertEqual(RegistryClient.accessURL(for: "s", in: capabilities), "https://a")
    }

    func testARegistryThatFailsSaysItsStatus() async {
        LayerStub.status = 503
        let registry = RegistryClient(session: LayerStub.session(), ledger: ledger)
        do {
            _ = try await registry.fetchResourceCaps(from: "https://cadc-west-01.canfar.net/reg/resource-caps")
            XCTFail("a 503 is an error")
        } catch {
            XCTAssertTrue(isTransient(error), "\(error)")
            guard case NetworkError.httpError(503, _) = error else { return XCTFail("\(error)") }
        }
    }

    // MARK: - Availability

    func testAvailabilityIsReadAsXML() {
        func read(_ inside: String) -> VOSIAvailability? {
            VOSIAvailability(Data(#"<v:availability xmlns:v="urn:v">\#(inside)</v:availability>"#.utf8))
        }
        XCTAssertEqual(read("<!-- <v:available>false</v:available> --><v:available>true</v:available >"),
                       VOSIAvailability(available: true, note: nil))
        XCTAssertEqual(read("<v:available>1</v:available><v:note>a &amp; b</v:note>"), VOSIAvailability(available: true, note: "a & b"))
        XCTAssertEqual(read("<v:available>0</v:available>"), VOSIAvailability(available: false, note: nil))
        XCTAssertNil(read("<v:available>perhaps</v:available>"))
    }

    private final class Count: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func add() { lock.withLock { count += 1 } }
        var value: Int { lock.withLock { count } }
    }
}

/// Answers every request with `status` and `body`, and keeps what it was asked.
private final class LayerStub: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var answer = (status: 200, body: Data("ok".utf8))
    nonisolated(unsafe) private static var requests: [URLRequest] = []

    static var status: Int {
        get { lock.withLock { answer.status } }
        set { lock.withLock { answer.status = newValue } }
    }
    static var body: Data {
        get { lock.withLock { answer.body } }
        set { lock.withLock { answer.body = newValue } }
    }
    static var seen: [URLRequest] { lock.withLock { requests } }

    static func reset() {
        lock.withLock {
            answer = (200, Data("ok".utf8))
            requests = []
        }
    }

    static func session(headers: [String: String]? = nil) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [LayerStub.self]
        configuration.httpAdditionalHeaders = headers
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let (status, body) = Self.lock.withLock { () -> (Int, Data) in
            Self.requests.append(request)
            return Self.answer
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
