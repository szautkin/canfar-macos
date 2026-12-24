// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Observation
import VerbinalKit

/// The Cube Viewer's tabs, each cube with a rendering state of its own. It
/// always has a tab: with nothing open, an empty one (QA 83, 83-H-7).
@Observable @MainActor
final class CubeTabHostModel {
    var documents = OpenDocuments([CubeViewerModel()]) {
        didSet {
            // A view may still hold a closed cube: nothing of it may go on running.
            for cube in oldValue.all where !documents.contains(cube.id) {
                cube.stopPlayback()
                cube.autoOrbit = false
            }
            guard documents.front != nil else {
                // The empty tab stays as it is; a cube closed leaves one.
                documents = OpenDocuments([oldValue.all.first(where: \.isBlank) ?? makeDocument()])
                return
            }
            // A cube out of sight draws nothing.
            for cube in tabs { cube.isHidden = cube !== documents.front }
        }
    }

    var activeTab: CubeViewerModel {
        guard let front = documents.front else { preconditionFailure("the Cube Viewer always has a tab") }
        return front
    }
}

extension CubeTabHostModel: ViewerTabHosting {
    func makeDocument() -> CubeViewerModel { CubeViewerModel() }

    /// Two or more, or the one with a cube in it, whose × closes it.
    var showsTabs: Bool { tabs.count > 1 || activeTab.fileURL != nil }
}

extension CubeViewerModel: ViewerDocument {
    static var documentKind: String { "cube" }
}
