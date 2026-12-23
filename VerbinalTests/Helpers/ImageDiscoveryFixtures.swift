// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
@testable import Verbinal

/// The probe's list of an image, as the coordinator reads it from storage.
enum DiscoveryFixtures {
    /// Where the coordinator looks for the list of `imageID`.
    static func manifestPath(_ imageID: String) -> String {
        "\(ProbeScript.homeSubdirectory)/manifests/\(ImageManifest.sanitize(imageID: imageID)).json"
    }

    /// A list with one package, so it is not a stub.
    static func manifest(_ imageID: String) -> Data {
        json(imageID, hash: "sha256:test", os: "ubuntu", version: "22.04", kernel: "test",
             dpkg: #"[{"name": "bash", "version": "5.2"}]"#)
    }

    /// What a failed probe writes: no packages, and `probeNotes` saying why.
    static func stubManifest(_ imageID: String) -> Data {
        json(imageID, hash: "sha256:syft", os: "unknown", version: "unknown", kernel: "unknown",
             notes: #", "probeNotes": "syft output unreadable: test stub""#)
    }

    private static func json(_ imageID: String, hash: String, os: String, version: String, kernel: String,
                             dpkg: String = "[]", notes: String = "") -> Data {
        Data("""
        {"schemaVersion": 2, "imageID": "\(imageID)", "contentHash": "\(hash)", "capturedAt": "2026-05-21T12:00:00Z",
         "osFamily": "\(os)", "osVersion": "\(version)", "kernel": "\(kernel)", "dpkgPackages": \(dpkg),
         "rpmPackages": [], "apkPackages": [], "pythonPackages": [], "rPackages": [], "condaEnvs": [], "capabilities": []\(notes)}
        """.utf8)
    }
}
