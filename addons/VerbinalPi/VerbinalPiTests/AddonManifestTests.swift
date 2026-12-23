// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit

/// Guards against Pi's baked-in `VerbinalAddon.plist` drifting from the
/// `AddonManifest` schema the host reads via `AddonRegistry.discoverInstalled()`.
/// A failing test here means a PR likely broke host-side addon discovery.
final class PiManifestTests: XCTestCase {

    /// The add-on's own files, read from the source tree: the test bundle holds no copy.
    private func sourceURL(_ path: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()       // VerbinalPiTests/
            .deletingLastPathComponent()       // VerbinalPi/
            .appendingPathComponent(path)
    }

    private func bakedManifest() throws -> AddonManifest {
        let data = try Data(contentsOf: sourceURL("VerbinalPi/Resources/VerbinalAddon.plist"))
        return try PropertyListDecoder().decode(AddonManifest.self, from: data)
    }

    func testBakedManifestDecodes() throws {
        let manifest = try bakedManifest()

        XCTAssertEqual(manifest.addonID, "com.codebg.Verbinal.addon.notebook")
        XCTAssertEqual(manifest.urlScheme, "verbinal-notebook")
        XCTAssertEqual(manifest.authRequirement, .cadcOptional)
        XCTAssertEqual(manifest.schemaVersion, AddonManifest.currentSchemaVersion)

        // Trust tier should pin to our team and the family keychain group.
        guard case .official(let teamID, let accessGroup) = manifest.trust else {
            XCTFail("Expected .official trust tier, got \(manifest.trust)")
            return
        }
        XCTAssertEqual(teamID, "A4ABW5VD88")
        XCTAssertEqual(accessGroup, "A4ABW5VD88.codebg.verbinal.family")
    }

    func testURLSchemeMatchesInfoPlist() throws {
        // The addon app's Info.plist must register the scheme the manifest advertises.
        let data = try Data(contentsOf: sourceURL("VerbinalPi/Info.plist"))
        let plist = try XCTUnwrap(PropertyListSerialization
            .propertyList(from: data, options: [], format: nil) as? [String: Any])

        let urlTypes = plist["CFBundleURLTypes"] as? [[String: Any]] ?? []
        let schemes = urlTypes.flatMap { ($0["CFBundleURLSchemes"] as? [String]) ?? [] }
        let scheme = try bakedManifest().urlScheme
        XCTAssertTrue(schemes.contains(scheme), "Info.plist CFBundleURLSchemes missing '\(scheme)': \(schemes)")
    }
}
