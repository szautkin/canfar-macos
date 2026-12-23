// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import SwiftUI
import VerbinalKit
@testable import Verbinal

/// What a person has open, for the layout tests and plan 95's screen oracles.
@MainActor
enum EverythingOpen {
    /// Signed in, a cube with a mark, a FITS tab with an image, a spectrum,
    /// and downloads in Research: one an assistant kept, with its files'
    /// sizes, chosen.
    static func state(in test: XCTestCase, longNames: Bool = false) async throws -> AppState {
        let state = AppState()
        state.auth.apply(username: "qa-person", userInfo: nil)
        state.storageSync.signedOut()
        let store = state.researchModel.observationStore
        for (index, target) in (longNames ? longTargets : ["M5", "NGC 6543 with a longer name", "Betelgeuse"]).enumerated() {
            var record = DownloadedObservation(
                publisherID: "ivo://cadc.nrc.ca/HST?half-\(index)-\(UUID().uuidString.prefix(6))", collection: "HST",
                observationID: "half-\(index)", targetName: target, instrument: "WFC3", filter: "F814W",
                ra: "", dec: "", startDate: "", calLevel: "2", localPath: "")
            record.files = (0...index).map {
                KeptFile(name: "\(stem(longNames))-\(index)-\($0).fits",
                         localPath: "/tmp/\(stem(longNames))-\(index)-\($0).fits", bookmarkData: nil,
                         size: 1_234_567_890, downloadedAt: Date())
            }
            if index == 0 {
                record.agentAttribution = AgentAttribution(proposalID: UUID(), originFingerprint: "abc123", originLabel: "qa/1",
                                                           appliedAt: Date(), summary: "kept for QA")
            }
            let kept = store.save(record)
            test.addTeardownBlock { @MainActor in store.remove(kept) }
            if index == 0 { state.researchModel.selectedObservation = kept }
        }
        let cube = try FITSTestFixtures.writeCube()
        test.addTeardownBlock { try? FileManager.default.removeItem(at: cube) }
        await state.cubeViewer.open(url: cube)
        let target = try XCTUnwrap(state.cubeViewer.markTarget)
        try state.marks.add(Mark(id: "m1", kind: .circle, anchor: .init(space: .data, x: 1, y: 0.5, z: 2),
                                 extent: .square(1), author: .user, createdAt: Date()), to: target)
        let tab = state.fitsTabHost.addTab()
        FITSTestFixtures.loadRamp(into: tab, path: "/tmp/half-screen.fits")
        tab.renderedImage = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)?.makeImage()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("half-\(UUID().uuidString).csv")
        var text = "wavelength [nm],flux (Jy),err\n"
        for i in 0..<2000 { text += "\(600 + Double(i) * 0.05),\(1 + sin(Double(i) / 30)),0.05\n" }
        try Data(text.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        for viewer in [state.specViewer, state.remoteAnalysis.workspace] {
            await viewer.open(url)
            for _ in 0..<500 where viewer.plot == nil { try await Task.sleep(for: .milliseconds(10)) }
            _ = try XCTUnwrap(viewer.plot, "the spectrum did not load")
        }
        return state
    }

    /// Long names, as people give them, French among them (plan 95 U1).
    static let longTargets = [
        "NGC 6543, la nébuleuse de l’Œil de Chat, au centre du champ de WFC3",
        "Messier 5 — amas globulaire du Serpent, champ nord-est, deuxième visite",
        "Betelgeuse (α Orionis) pendant la grande baisse d’éclat de 2019–2020",
    ]

    private static func stem(_ long: Bool) -> String {
        long ? "hst_wfc3_ngc6543_oeil_de_chat_visite_deux_drizzle_final_calibre" : "half"
    }
}
