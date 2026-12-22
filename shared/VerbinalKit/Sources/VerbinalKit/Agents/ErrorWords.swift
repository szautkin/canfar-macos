// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// An error in words, as a person or an assistant reads them: what it says
/// of itself, never the Swift value's own description. "\(error)" put
/// `AstronomyOpenError(message: "text.fits is not a FITS file…")` in a tool's
/// answer and in Pending (QA 79 F-B5b).
public func errorWords(_ error: any Error) -> String {
    switch error {
    case let apply as ProposalApplyError: return apply.message
    case let reason as ToolFailureReason: return reason.message
    case let localized as LocalizedError:
        if let words = localized.errorDescription, !words.isEmpty { return words }
    default: break
    }
    let bridged = error as NSError
    // Any NSError that was given words says them.
    if let words = bridged.userInfo[NSLocalizedDescriptionKey] as? String, !words.isEmpty { return words }
    // Foundation's own errors (URLError, CocoaError, POSIX) carry their words.
    if domainsWithWords.contains(bridged.domain) { return bridged.localizedDescription }
    return String(describing: error)
}

private let domainsWithWords: Set<String> = [
    NSURLErrorDomain, NSCocoaErrorDomain, NSPOSIXErrorDomain, NSOSStatusErrorDomain,
]
