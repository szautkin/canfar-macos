// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// A source open in Spec Viewer named by a key (plan 59 0.2): every tool
/// that takes `source` or `sources` comes here, so the kit's one rule
/// (`SourceKey`) is the only one — an id or its start, a spectrum's index,
/// an identity, a title or file name in any case — and a key two sources
/// share is refused naming both.
extension SpecViewerModel {
    /// Every source open, of every kind, as a key names it: the spectra
    /// with their index, then the images, then the photometry.
    var keyCandidates: [SourceKey.Candidate] {
        sources.enumerated().map { index, source in
            SourceKey.Candidate(id: source.id, identity: source.identity, title: source.title,
                                fileName: source.url.lastPathComponent, index: index, detail: source.listDetail)
        }
        + images.map {
            SourceKey.Candidate(id: $0.id, identity: $0.identity, title: $0.title, fileName: $0.url.lastPathComponent,
                                index: nil, detail: $0.listDetail)
        }
        + photometry.map {
            SourceKey.Candidate(id: $0.id, identity: $0.identity, title: $0.title, fileName: $0.url.lastPathComponent,
                                index: nil, detail: $0.listDetail)
        }
    }

    /// What a source open is: a spectrum, an image or photometry.
    func kind(of id: UUID) -> AnalysisDescriptor.DataKind? {
        if sources.contains(where: { $0.id == id }) { return .spectrum }
        if images.contains(where: { $0.id == id }) { return .image }
        if photometry.contains(where: { $0.id == id }) { return .photometry }
        return nil
    }

    /// The source `key` names, of one of `kinds`. Refused, as a tool says
    /// it: none open by that key, several, or one of another kind — said.
    func source(named key: String, of kinds: Set<AnalysisDescriptor.DataKind> = Set(AnalysisDescriptor.DataKind.allCases))
        throws(ToolFailureReason) -> (id: UUID, title: String, kind: AnalysisDescriptor.DataKind) {
        switch SourceKey.resolve(key, among: keyCandidates) {
        case .failure(.none):
            throw .unknownTarget("No source “\(key)” is open in Spec Viewer: get_spec_view lists them")
        case .failure(let problem):
            throw .invalidArgument(problem.english)
        case .success(let found):
            guard let kind = kind(of: found.id) else { throw .unknownTarget("No source “\(key)” is open in Spec Viewer") }
            guard kinds.contains(kind) else {
                let wanted = kinds.sorted { $0.rawValue < $1.rawValue }.map(\.said.one).joined(separator: " or ")
                throw .invalidArgument("“\(key)” is \(kind == .image ? "an" : "a") \(kind.said.one), not \(wanted.hasPrefix("i") ? "an" : "a") \(wanted)")
            }
            return (found.id, found.title, kind)
        }
    }

    /// The spectrum `key` names.
    func spectrum(named key: String) throws(ToolFailureReason) -> SpecSource {
        let found = try source(named: key, of: [.spectrum])
        guard let spectrum = sources.first(where: { $0.id == found.id }) else {
            throw .unknownTarget("No spectrum “\(key)” is open in Spec Viewer")
        }
        return spectrum
    }
}
