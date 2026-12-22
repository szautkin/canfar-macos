// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import VerbinalKit

final class AddonRegistryTests: XCTestCase {

    private var bundle: URL!

    override func setUpWithError() throws {
        bundle = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).app")
        try FileManager.default.createDirectory(at: bundle.appendingPathComponent("Contents/Resources"),
                                                withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: bundle)
    }

    private func load(_ plist: some Encodable) throws -> Result<InstalledAddon, InstalledAddon.LoadError> {
        try PropertyListEncoder().encode(plist)
            .write(to: bundle.appendingPathComponent("Contents/Resources/VerbinalAddon.plist"))
        return InstalledAddon.load(fromBundleAt: bundle)
    }

    private func manifest(scheme: String) -> AddonManifest {
        AddonManifest(addonID: "com.codebg.Verbinal.addon.test", displayName: "T", subtitle: "s",
                      urlScheme: scheme, version: "1", minimumHostVersion: "1",
                      capabilities: [], authRequirement: .none, trust: .community(homepageURL: nil))
    }

    func testANewerSchemaIsSaidThoughItDoesNotDecode() throws {
        guard case .failure(.schemaTooNew(got: 2, supported: 1)) = try load(["schemaVersion": 2]) else {
            return XCTFail("expected schemaTooNew")
        }
    }

    func testOnlyAVerbinalSchemeLoads() throws {
        guard case .success = try load(manifest(scheme: "verbinal-test")) else { return XCTFail("expected a load") }
        for scheme in ["file", "https", "verbinal-a b"] {
            guard case .failure(.badURLScheme) = try load(manifest(scheme: scheme)) else {
                return XCTFail("\(scheme) must not load")
            }
        }
    }
}
