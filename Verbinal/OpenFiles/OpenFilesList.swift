// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import VerbinalKit

/// The files open on one screen, as the menu acts on them, whichever viewer
/// it is (plan 99): tabs, or Spec Viewer's list.
@MainActor
protocol OpenFilesList: AnyObject {
    /// What ⌘W closes, by name; nil when it is the window.
    var closeTitle: LocalizedStringKey? { get }
    func closeFront()
    /// There is another file to go to.
    var hasOthers: Bool { get }
    /// Shows the file `step` places on, round the list.
    func showNeighbour(_ step: Int)
    /// New Tab, where files are in tabs.
    var newTabAction: (@MainActor () -> Void)? { get }
}

extension ViewerTabHosting where Self: OpenFilesList {
    var closeTitle: LocalizedStringKey? { showsTabs ? "Close Tab" : nil }
    func closeFront() { closeActiveTab() }
    var hasOthers: Bool { tabs.count > 1 }
    func showNeighbour(_ step: Int) {
        if let tab = documents.neighbour(step) { show(tab) }
    }
    var newTabAction: (@MainActor () -> Void)? { { self.newTab() } }
}

extension FITSTabHostModel: OpenFilesList {}
extension CubeTabHostModel: OpenFilesList {}

/// Spec Viewer's list: by its order, spectra, then images, then photometry.
extension SpecViewerModel: OpenFilesList {
    private var shownID: SpecSource.ID? { selectedImage?.id ?? selectedPhotometry?.id ?? selected?.id }

    var closeTitle: LocalizedStringKey? { shownID == nil ? nil : "Close File" }
    func closeFront() {
        if let shownID { close(shownID) }
    }
    var hasOthers: Bool { openFiles.count > 1 }
    func showNeighbour(_ step: Int) {
        let ids = openFiles.map(\.id)
        guard hasOthers, let here = shownID.flatMap(ids.firstIndex(of:)) else { return }
        selectedID = ids[((here + step) % ids.count + ids.count) % ids.count]
    }
    var newTabAction: (@MainActor () -> Void)? { nil }
}

extension AppState {
    /// The files of the screen showing, where it has any to go between. Not
    /// Remote Analysis's: a source there is its project's, and closing it
    /// takes it out of the project.
    var openFiles: (any OpenFilesList)? {
        switch currentMode {
        case .fitsViewer: fitsTabHost
        case .cubeViewer: cubeTabHost
        case .specViewer: specViewer
        default: nil
        }
    }
}
