// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import os
import XCTest
import VerbinalKit
@testable import Verbinal

/// The registry credentials Image Discovery and AI Compute each keep, and
/// the fields they are typed in; the secrets in a dictionary, never in the
/// Mac's Keychain.
@MainActor
final class RegistryCredentialsStoreTests: XCTestCase {

    private final class Vault {
        var kept: [String: String] = [:]
        var locked = false
        struct Locked: LocalizedError { var errorDescription: String? { "The Keychain is locked." } }

        var secrets: RegistrySecrets {
            func open() throws { if locked { throw Locked() } }
            return RegistrySecrets(read: { try open(); return self.kept[$0] },
                                   write: { try open(); self.kept[$1] = $0 },
                                   remove: { try open(); self.kept[$0] = nil })
        }
    }

    private let suite = "test.registry.\(UUID().uuidString)"
    private let vault = Vault()

    override func tearDown() async throws {
        MockURLProtocol.requestHandler = nil
        UserDefaults().removePersistentDomain(forName: suite)
    }

    private func store(changes: ChangeLog = ChangeLog(), prefix: String = "test.one") throws -> RegistryCredentialsStore {
        RegistryCredentialsStore(feature: "Test", keyPrefix: prefix, secrets: vault.secrets,
                                 userDefaults: try XCTUnwrap(UserDefaults(suiteName: suite)), changes: changes)
    }

    // MARK: - What is kept

    /// The keys the app has written since 1.2: another prefix would lose what
    /// the person set.
    func testEachFeatureKeepsItsHostAndUsernameWhereItAlwaysDid() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let images = ImageDiscoverySettingsService(userDefaults: defaults, changes: ChangeLog(), secrets: vault.secrets)
        images.credentials.setRegistryHost("a.example.org")
        images.credentials.setUsername("alice")
        let compute = AIComputeSettingsService(userDefaults: defaults, changes: ChangeLog(), secrets: vault.secrets)
        XCTAssertEqual(compute.settings.registryHost, "images.canfar.net", "one does not fill in the other")
        compute.credentials.setUsername("bob")
        XCTAssertEqual(defaults.string(forKey: "com.codebg.Verbinal.imageDiscovery.registryHost"), "a.example.org")
        XCTAssertEqual(defaults.string(forKey: "com.codebg.Verbinal.imageDiscovery.username"), "alice")
        XCTAssertEqual(defaults.string(forKey: "com.codebg.Verbinal.aiCompute.username"), "bob")
        XCTAssertNil(defaults.string(forKey: "com.codebg.Verbinal.aiCompute.registryHost"))
    }

    func testASecretIsItsHostAndUsernamesAlone() throws {
        let store = try store()
        store.setUsername("alice")
        try store.setSecret(" s3cret\n")
        XCTAssertEqual(vault.kept, ["images.canfar.net:alice": "s3cret"])
        XCTAssertTrue(store.hasSecret)
        XCTAssertEqual(store.login()?.secret, "s3cret")
        store.setRegistryHost("harbor.example.org")
        XCTAssertFalse(store.hasSecret, "none is kept for the other host")
        XCTAssertNil(store.login())
        store.setRegistryHost("images.canfar.net")
        XCTAssertTrue(store.hasSecret)
        XCTAssertTrue(try self.store().hasSecret, "found again at the next launch")
        try store.clearSecret()
        XCTAssertEqual(vault.kept, [:])
        XCTAssertFalse(store.hasSecret)
    }

    func testASecretNeedsAUsername() throws {
        let store = try store()
        XCTAssertThrowsError(try store.setSecret("s3cret"))
        XCTAssertEqual(vault.kept, [:])
    }

    /// The log says a secret was saved or removed, never what it is.
    func testChangesAreRecordedWithoutTheSecret() throws {
        let changes = ChangeLog()
        let said = OSAllocatedUnfairLock<[String]>(initialState: [])
        changes.observe { change in said.withLock { $0.append("\(change.kind): \(change.what)") } }
        let store = try store(changes: changes)
        store.setUsername("alice")
        store.setUsername(" alice ")
        try store.setSecret("s3cret")
        try store.clearSecret()
        try store.clearSecret()
        XCTAssertEqual(said.withLock { $0 }, [
            "change_setting: the Test registry username to alice",
            "save_secret: the Test registry secret for alice at images.canfar.net",
            "remove_secret: the Test registry secret for alice at images.canfar.net"
        ])
    }

    func testAResetThatCannotRemoveTheSecretChangesNothing() throws {
        let store = try store()
        store.setRegistryHost("harbor.example.org")
        store.setUsername("alice")
        try store.setSecret("s3cret")
        vault.locked = true
        XCTAssertThrowsError(try store.reset())
        XCTAssertEqual(store.username, "alice")
        XCTAssertTrue(store.hasSecret)
        vault.locked = false
        try store.reset()
        XCTAssertTrue(store.isDefault)
        XCTAssertEqual(vault.kept, [:])
    }

    // MARK: - The test

    func testAKeychainThatCannotBeReadIsNotAMissingSecret() async throws {
        let store = try store()
        store.setUsername("alice")
        try store.setSecret("s3cret")
        vault.locked = true
        guard case .missingConfiguration(let reason) = await store.test(session: MockURLProtocol.mockSession()) else {
            return XCTFail("expected missingConfiguration")
        }
        XCTAssertTrue(reason.contains("The Keychain is locked."), reason)
        XCTAssertNil(store.login(), "an image is asked for without credentials")
    }

    func testATestSendsTheKeptSecretToTheRealmAlone() async throws {
        let store = try store()
        store.setUsername("alice")
        try store.setSecret("s3cret")
        MockURLProtocol.requestHandler = { request in
            let url = request.url!
            let basic = "Basic \(Data("alice:s3cret".utf8).base64EncodedString())"
            let realm = url.path == "/token"
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), realm ? basic : nil)
            let challenge = ["WWW-Authenticate": #"Bearer realm="https://images.canfar.net/token",service="harbor""#]
            return (HTTPURLResponse(url: url, statusCode: realm ? 200 : 401, httpVersion: nil,
                                    headerFields: realm ? nil : challenge)!, Data())
        }
        guard case .success = await store.test(session: MockURLProtocol.mockSession()) else { return XCTFail("refused") }
    }

    // MARK: - The fields

    func testTheFieldsAreSavedWithTheSecretTheyFile() throws {
        let store = try store(), form = RegistryCredentialsForm()
        form.show(store)
        XCTAssertEqual(form.host, "images.canfar.net")
        form.host = "https://harbor.example.org/"
        form.username = "alice"
        form.secret = "s3cret"
        form.saveSecret(in: store)
        XCTAssertEqual(vault.kept, ["harbor.example.org:alice": "s3cret"])
        XCTAssertEqual(form.host, "harbor.example.org", "as it is kept")
        XCTAssertEqual(form.secret, "")
        XCTAssertTrue(form.savedSecret)
    }

    func testBlanksAreNoSecretAndRemoveNone() throws {
        let store = try store(), form = RegistryCredentialsForm()
        store.setUsername("alice")
        try store.setSecret("s3cret")
        form.show(store)
        form.secret = "  \n"
        XCTAssertFalse(form.canSaveSecret)
        form.saveSecret(in: store)
        XCTAssertEqual(vault.kept.count, 1)
        form.username = " "
        form.secret = "another"
        XCTAssertFalse(form.canSaveSecret, "one needs a username")
        form.show(store)
        form.secret = "another"
        XCTAssertTrue(form.canSaveSecret)
        XCTAssertFalse(form.savedSecret)
    }

    func testASaveThatFailsKeepsWhatWasTyped() throws {
        let store = try store(), form = RegistryCredentialsForm()
        form.show(store)
        form.username = "alice"
        form.secret = "s3cret"
        vault.locked = true
        form.saveSecret(in: store)
        XCTAssertEqual(form.problem, "The Keychain is locked.")
        XCTAssertEqual(form.secret, "s3cret")
        vault.locked = false
        form.saveSecret(in: store)
        XCTAssertNil(form.problem)
    }

    /// An answer about credentials changed since is not shown.
    func testATestOfWhatHasChangedIsDropped() async throws {
        let store = try store(), form = RegistryCredentialsForm()
        store.setUsername("alice")
        try store.setSecret("s3cret")
        form.show(store)
        MockURLProtocol.requestHandler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data())
        }
        XCTAssertTrue(form.canTest(store))
        form.test(store, session: MockURLProtocol.mockSession())
        XCTAssertTrue(form.isTesting)
        form.host = "harbor.example.org"
        form.saveHost(in: store)
        XCTAssertFalse(form.isTesting)
        XCTAssertFalse(form.canTest(store), "no secret is kept for that host")

        form.host = "images.canfar.net"
        form.test(store, session: MockURLProtocol.mockSession())
        for _ in 0..<500 where form.outcome == nil { try await Task.sleep(for: .milliseconds(10)) }
        guard case .success = form.outcome else { return XCTFail("\(String(describing: form.outcome))") }
        XCTAssertFalse(form.isTesting)
    }
}
