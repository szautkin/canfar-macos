// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

final class StorageServiceTests: XCTestCase {

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    private func makeService() -> StorageService {
        StorageService(network: NetworkClient(session: MockURLProtocol.mockSession()))
    }

    private func xmlResponse(_ xml: String) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: URL(string: "https://ws-uv.canfar.net/arc/nodes/home/testuser?limit=0")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: nil
        )!
        return (response, Data(xml.utf8))
    }

    func testGetQuotaParsesVOSpaceXML() async throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <vos:node xmlns:vos="http://www.ivoa.net/xml/VOSpace/v2.1"
                  uri="vos://cadc.nrc.ca~arc/home/testuser">
            <vos:properties>
                <vos:property uri="ivo://ivoa.net/vospace/core#quota">107374182400</vos:property>
                <vos:property uri="ivo://ivoa.net/vospace/core#length">53687091200</vos:property>
                <vos:property uri="ivo://ivoa.net/vospace/core#date">2026-03-25T12:00:00.000</vos:property>
            </vos:properties>
        </vos:node>
        """

        MockURLProtocol.requestHandler = { _ in self.xmlResponse(xml) }

        let quota = try await makeService().getQuota(username: "testuser")

        XCTAssertEqual(quota.quotaBytes, 107_374_182_400)
        XCTAssertEqual(quota.usedBytes, 53_687_091_200)
        XCTAssertEqual(quota.quotaGB, 107.374182400, accuracy: 0.001, "decimal GB")
        XCTAssertEqual(quota.usedGB, 53.687091200, accuracy: 0.001)
        XCTAssertEqual(quota.usagePercent, 50.0, accuracy: 0.001)
    }

    func testAQuotaLaidOutOnItsOwnLinesIsRead() async throws {
        let xml = """
        <node><properties>
          <property uri="ivo://ivoa.net/vospace/core#quota">
            100
          </property>
          <property uri="ivo://ivoa.net/vospace/core#length"> 40 </property>
        </properties></node>
        """
        MockURLProtocol.requestHandler = { _ in self.xmlResponse(xml) }
        let quota = try await makeService().getQuota(username: "testuser")
        XCTAssertEqual(quota.quotaBytes, 100)
        XCTAssertEqual(quota.usedBytes, 40)
    }

    func testAPageThatIsNoNodeIsNotAZeroQuota() async {
        for page in ["<html><body>Sign in to the network</body></html>", "<html><body>cut off", ""] {
            MockURLProtocol.requestHandler = { _ in self.xmlResponse(page) }
            do {
                _ = try await makeService().getQuota(username: "testuser")
                XCTFail("read a quota from \(page)")
            } catch {
                XCTAssertTrue(error is StorageError, "\(error)")
            }
        }
    }

    func testTheQuotaIsAskedOfTheUsersNodeAsXML() async throws {
        let asked = Locked<URLRequest?>(nil)
        let (response, data) = xmlResponse("<node><properties/></node>")
        MockURLProtocol.requestHandler = { request in
            asked.set(request)
            return (response, data)
        }
        _ = try await makeService().getQuota(username: "testuser")
        let request = try XCTUnwrap(asked.value)
        XCTAssertEqual(request.url, URL(string: APIEndpoints().storageURL("testuser")))
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "text/xml")
    }

    func testARefusedQuotaThrowsItsStatus() async {
        for status in [403, 500] {
            MockURLProtocol.requestHandler = { request in
                (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data())
            }
            do {
                _ = try await makeService().getQuota(username: "testuser")
                XCTFail("read a quota from \(status)")
            } catch let NetworkError.httpError(code, _) {
                XCTAssertEqual(code, status)
            } catch {
                XCTFail("\(status): \(error)")
            }
        }
    }

    func testBytesThatAreNoTextAreInvalidXML() async {
        let (response, _) = xmlResponse("")
        MockURLProtocol.requestHandler = { _ in (response, Data([0xFF, 0xFE, 0xC3, 0x28])) }
        do {
            _ = try await makeService().getQuota(username: "testuser")
            XCTFail("read a quota from bytes that are no text")
        } catch {
            guard case StorageError.invalidXML = error else { return XCTFail("\(error)") }
        }
    }

    /// A value that is no number says nothing, as a node with none does.
    func testAValueThatIsNoNumberReadsAsZero() async throws {
        let xml = """
        <node><properties>
          <property uri="ivo://ivoa.net/vospace/core#quota">lots</property>
          <property uri="ivo://ivoa.net/vospace/core#length">40</property>
        </properties></node>
        """
        MockURLProtocol.requestHandler = { _ in self.xmlResponse(xml) }
        let quota = try await makeService().getQuota(username: "testuser")
        XCTAssertEqual(quota.quotaBytes, 0)
        XCTAssertEqual(quota.usedBytes, 40)
    }

    func testGetQuotaHandlesMissingProperties() async throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <vos:node xmlns:vos="http://www.ivoa.net/xml/VOSpace/v2.1">
            <vos:properties>
            </vos:properties>
        </vos:node>
        """

        MockURLProtocol.requestHandler = { _ in self.xmlResponse(xml) }

        let quota = try await makeService().getQuota(username: "testuser")

        XCTAssertEqual(quota.quotaBytes, 0)
        XCTAssertEqual(quota.usedBytes, 0)
    }
}
