// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Which of an observation's files hold a spectrum, from their headers
/// alone, read where they are (plan 55 tier 1.5). A plane's science files
/// share one `productType`: TOI-1235's calibrated plane holds an `_flt`, an
/// `_x1d` and an `_x2d`, and only the `_x1d` is a spectrum. Its name would
/// be a guess, and true of HST only; its headers say.
public enum PlaneSpectra {
    /// A file of the observation, and what it holds.
    public struct File: Sendable, Equatable {
        public let artifact: CAOM2Observation.Artifact
        /// Its plane's product ID.
        public let plane: String
        public let content: FITSContent

        public var name: String { Self.name(of: artifact.uri) }
        public var isSpectrum: Bool { content == .spectrum }

        public init(artifact: CAOM2Observation.Artifact, plane: String, content: FITSContent) {
            self.artifact = artifact
            self.plane = plane
            self.content = content
        }

        /// `mast:HST/product/ofhjnq010_x1d.fits` → `ofhjnq010_x1d.fits`.
        public static func name(of uri: String) -> String {
            String(uri.split(whereSeparator: { $0 == "/" || $0 == ":" }).last ?? Substring(uri))
        }
    }

    /// At most this many files' headers are read for one observation.
    public static let limit = 8

    /// The planes whose files are read: the one `productID` names; else
    /// those that are spectra; else all of them (a publisher ID that names
    /// no plane, as HST's `ofhjnq010/ofhjnq010` does). Calibrated first.
    public static func planes(of observation: CAOM2Observation, productID: String) -> [CAOM2Observation.Plane] {
        if let named = observation.planes.first(where: { $0.productID == productID }) { return [named] }
        let spectra = observation.planes.filter { $0.dataProductType?.lowercased() == "spectrum" }
        return (spectra.isEmpty ? observation.planes : spectra)
            .sorted { ($0.calibrationLevel ?? -1) > ($1.calibrationLevel ?? -1) }
    }

    /// The files worth reading: FITS files, gzip ones too (not fpack's), that
    /// are science or say nothing of what they are; at most `limit`, in the
    /// planes' order.
    public static func candidates(in planes: [CAOM2Observation.Plane]) -> [(plane: String, artifact: CAOM2Observation.Artifact)] {
        let found = planes.flatMap { plane in plane.artifacts.map { (plane: plane.productID, artifact: $0) } }
            .filter { isReadableFITS($0.artifact) }
        return Array(found.prefix(limit))
    }

    static func isReadableFITS(_ artifact: CAOM2Observation.Artifact) -> Bool {
        let type = artifact.productType?.lowercased()
        guard type == nil || type == "science" else { return false }
        let ext = (Gzip.inner(File.name(of: artifact.uri)) as NSString).pathExtension.lowercased()
        return ["fits", "fit", "fts"].contains(ext)
    }

    /// What each candidate holds, its headers read through `open` — a source
    /// that reads the file where it is, by ranges; nil when it cannot be read.
    /// All at once, in the candidates' order.
    public static func find(in planes: [CAOM2Observation.Plane],
                            open: @escaping @Sendable (CAOM2Observation.Artifact) async -> (any CubeDataSource)?) async -> [File] {
        let candidates = candidates(in: planes)
        let contents = await withTaskGroup(of: (Int, FITSContent).self) { group in
            for (index, candidate) in candidates.enumerated() {
                group.addTask {
                    guard let source = await open(candidate.artifact) else { return (index, .nothing) }
                    return (index, await FITSContent.of(source: source))
                }
            }
            var found: [Int: FITSContent] = [:]
            for await (index, content) in group { found[index] = content }
            return found
        }
        return candidates.enumerated().map { index, candidate in
            File(artifact: candidate.artifact, plane: candidate.plane, content: contents[index] ?? .nothing)
        }
    }
}
