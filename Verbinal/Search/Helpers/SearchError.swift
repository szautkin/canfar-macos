// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// MARK: - Errors

enum SearchError: LocalizedError {
    case parseError(String)
    case networkError(String)
    case queryError(String)

    /// A search's failure in words: an archive that did not answer, or
    /// could not be reached, says so — "The request timed out." did not
    /// say who (plan 21 D5). How it ended is `RequestOutcome`'s to say
    /// (plan 23); this words it for the search.
    static func describing(_ error: Error) -> String {
        guard let urlError = error as? URLError else { return error.localizedDescription }
        switch RequestOutcome(error: urlError) {
        case .timedOut:
            let wait = Duration.seconds(RequestTimeout.standard).formatted(.units(allowed: [.minutes, .seconds], width: .wide))
            return String(localized: "CADC's archive is not answering — no reply in \(wait). Try again later.")
        case .unreachable:
            return String(localized: "CADC's archive cannot be reached. Try again later.")
        case .offline:
            return String(localized: "This Mac is not connected to the internet.")
        default:
            return urlError.localizedDescription
        }
    }

    var errorDescription: String? {
        switch self {
        case .parseError(let msg): return msg
        case .networkError(let msg): return msg
        case .queryError(let msg): return msg
        }
    }
}
