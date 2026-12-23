// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Observation

/// Multi-document host for spectral cubes, matching the FITS tab host's
/// ownership pattern while keeping each cube's rendering state independent.
@Observable @MainActor
final class CubeTabHostModel {
    var tabs: [CubeViewerModel] = [CubeViewerModel()] {
        didSet { hideOtherTabs() }
    }
    var activeTabIndex = 0 {
        didSet { hideOtherTabs() }
    }

    var activeTab: CubeViewerModel {
        tabs[min(max(activeTabIndex, 0), tabs.count - 1)]
    }

    private func hideOtherTabs() {
        for (index, tab) in tabs.enumerated() { tab.isHidden = index != activeTabIndex }
    }

    /// Opens `url` in a new tab. The UI keeps a failed tab so its error
    /// stays visible; agent callers use `openFileDiscardingFailure(url:)`.
    /// Callers go through `openFile(url:)`, which reuses a tab already
    /// showing the file.
    @discardableResult
    func openNewTab(url: URL) async -> CubeViewerModel {
        let model = CubeViewerModel()
        tabs.append(model)
        activeTabIndex = tabs.count - 1
        await model.open(url: url)
        return model
    }

    /// The last tab closed leaves the viewer empty, as the FITS Viewer does:
    /// it keeps one tab, with nothing in it (QA 83, 83-H-7).
    func closeTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        // A view may still hold the closed tab: nothing of it may go on running.
        if tabs.count > 1 || tabs[index].fileURL != nil {
            tabs[index].stopPlayback()
            tabs[index].autoOrbit = false
        }
        guard tabs.count > 1 else {
            if tabs[index].fileURL != nil { tabs = [CubeViewerModel()] }
            activeTabIndex = 0
            return
        }
        tabs.remove(at: index)
        // The tab on screen stays on screen.
        if index < activeTabIndex { activeTabIndex -= 1 }
        activeTabIndex = min(activeTabIndex, tabs.count - 1)
    }

    /// Whether the tabs show: two or more, or the one with a cube in it,
    /// whose × closes it.
    var showsTabs: Bool { tabs.count > 1 || tabs.first?.fileURL != nil }
}

extension CubeTabHostModel: ViewerTabHosting {}

extension CubeViewerModel: ViewerDocument {
    static var documentKind: String { "cube" }
}
