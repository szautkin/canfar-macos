// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import VerbinalKit

extension ListRecentFilesTool {
    static func fits(_ snapshot: @escaping @Sendable () async -> [Entry]) -> ListRecentFilesTool {
        ListRecentFilesTool(definition: definition("list_recent_fits", "List recently opened FITS Viewer files, newest first — what its empty screen offers; open one with open_fits_file."),
                            snapshot: snapshot)
    }
}

extension AppState {
    func makeListRecentFITSTool() -> ListRecentFilesTool {
        ListRecentFilesTool.fits { await RecentFiles.fits.present().map { .init(name: $0.name, path: $0.path) } }
    }
}
