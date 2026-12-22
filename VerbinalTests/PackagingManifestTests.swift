// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// The files the store and macOS read about the app, as the sources keep them.
final class PackagingManifestTests: XCTestCase {
    private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    private func plist(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: root.appending(path: path))
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    /// Apple's own reader forgives text after `</plist>`; XML tools do not.
    func testEveryPropertyListIsWellFormedXML() throws {
        let paths = ["ExportOptions.plist", "ExportOptions-iOS.plist",
                     "Verbinal/Info.plist", "Verbinal/Info-iOS.plist",
                     "Verbinal/Verbinal.entitlements", "Verbinal/Verbinal-iOS.entitlements",
                     "Verbinal/PrivacyInfo.xcprivacy", "Verbinal/iOS/PrivacyInfo.xcprivacy"]
        for path in paths {
            let parser = XMLParser(data: try Data(contentsOf: root.appending(path: path)))
            XCTAssertTrue(parser.parse(), "\(path): \(String(describing: parser.parserError))")
        }
    }

    /// Only the types Apple lists; of those, the ones Verbinal sends.
    func testThePrivacyManifestDeclaresTypesAppleDefines() throws {
        let manifest = try plist("Verbinal/PrivacyInfo.xcprivacy")
        let types = try XCTUnwrap(manifest["NSPrivacyCollectedDataTypes"] as? [[String: Any]])
        XCTAssertEqual(types.compactMap { $0["NSPrivacyCollectedDataType"] as? String },
                       ["NSPrivacyCollectedDataTypeUserID"])
    }

    /// Verbinal offers itself for FITS files (and gzipped ones), not for every file.
    func testTheMacOpensFITSFilesOnly() throws {
        let info = try plist("Verbinal/Info.plist")
        let documents = try XCTUnwrap(info["CFBundleDocumentTypes"] as? [[String: Any]])
        XCTAssertEqual(documents.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] },
                       ["gov.nasa.gsfc.fits", "org.gnu.gnu-zip-archive"])
        let imported = try XCTUnwrap(info["UTImportedTypeDeclarations"] as? [[String: Any]])
        let tags = try XCTUnwrap(imported.first?["UTTypeTagSpecification"] as? [String: Any])
        XCTAssertEqual(Set(tags["public.filename-extension"] as? [String] ?? []), FileHelper.fitsExtensions)
    }
}
