// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// Ticket 017: the shared sha256Hex helper is a real SHA-256 (the same
/// algorithm the old CryptoKit path used, so script hashes are preserved),
/// and both probe scripts derive a stable 12-char lowercase-hex scriptHash
/// from it.
final class ImageProbeScriptHashTests: XCTestCase {

    func testKnownSHA256Vectors() {
        // Standard SHA-256 test vectors.
        XCTAssertEqual(ImageProbeScriptHash.sha256Hex(of: ""),
                       "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(ImageProbeScriptHash.sha256Hex(of: "abc"),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    private func assertScriptHash(_ hash: String, _ label: String) {
        XCTAssertEqual(hash.count, 12, "\(label) scriptHash must be 12 chars")
        XCTAssertTrue(hash.allSatisfy { "0123456789abcdef".contains($0) },
                      "\(label) scriptHash must be lowercase hex, got \(hash)")
    }

    /// From the body alone, so the same at every launch: a per-process salt
    /// would upload the script again each time.
    func testProbeScriptHashIsStableHex() {
        XCTAssertEqual(ProbeScript.scriptHash, String(ImageProbeScriptHash.sha256Hex(of: ProbeScript.body).prefix(12)))
        assertScriptHash(ProbeScript.scriptHash, "ProbeScript")
    }

    func testInspectorScriptHashIsStableHex() {
        XCTAssertEqual(InspectorScript.scriptHash,
                       String(ImageProbeScriptHash.sha256Hex(of: InspectorScript.body).prefix(12)))
        assertScriptHash(InspectorScript.scriptHash, "InspectorScript")
    }

    func testProbeAndInspectorHashesDiffer() {
        // Different script bodies -> different identities (sanity that each
        // hashes its own body, not a shared constant).
        XCTAssertNotEqual(ProbeScript.scriptHash, InspectorScript.scriptHash)
    }
}
