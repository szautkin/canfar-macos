// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A URLProtocol subclass that intercepts all requests for testing.
/// Use `MockURLProtocol.mockSession()` to create a URLSession that routes
/// through this protocol, then set `requestHandler` to control responses.
final class MockURLProtocol: URLProtocol {
    /// Set this before each test to define the mock response.
    /// Written by tests and read on URLSession's queue, so behind a lock.
    static var requestHandler: ((URLRequest) throws -> (HTTPURLResponse, Data))? {
        get { handler.value }
        set { handler.set(newValue) }
    }
    private static let handler = Locked<((URLRequest) throws -> (HTTPURLResponse, Data))?>(nil)

    override class func canInit(with request: URLRequest) -> Bool { true }
    /// Download / upload tasks consult the task-based entry point on some
    /// OS versions; without it, `URLSession.download` can bypass the mock.
    override class func canInit(with task: URLSessionTask) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.requestHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }

        // URLSession may convert httpBody to httpBodyStream internally.
        // Reconstruct the body data so tests can inspect request.httpBody.
        var resolved = request
        if resolved.httpBody == nil, let stream = request.httpBodyStream {
            resolved.httpBody = Self.readStream(stream)
        }

        do {
            let (response, data) = try handler(resolved)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    private static func readStream(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: 4096)
            guard read > 0 else { break }
            data.append(buffer, count: read)
        }
        return data
    }

    override func stopLoading() {}

    /// Returns a URLSession configured to use this mock protocol.
    static func mockSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: config)
    }
}
