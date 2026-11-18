// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// Where one CANFAR run's files are, in a folder of the person's home:
/// their project's in storage (`Verbinal-Analysis/<name>`), or Verbinal's
/// scratch for a project on the Mac (D4). Each run has its own folder,
/// `runs/<id>/`, and nothing is written over: a request sent twice, or a
/// session reaped mid-run, harms nothing (plan 55 "A run on CANFAR").
struct AnalysisRunFolder: Sendable, Equatable {
    /// From the person's home, without a leading `/`.
    let workdir: String
    let runID: String

    /// Verbinal's scratch, for runs of a project kept on the Mac.
    static let scratch = ".verbinal/exec/scratch"

    /// From `workdir`, as the package reads them.
    var run: String { "runs/\(runID)" }
    var request: String { "\(run)/request.json" }
    var result: String { "\(run)/result.json" }
    /// The environment's report, when the run checked it first.
    var check: String { "\(run)/check.json" }
    func input(_ index: Int) -> String { "\(run)/inputs/\(index).ecsv" }
    /// An image sent with the run from this Mac.
    func image(_ index: Int) -> String { "\(run)/inputs/\(index).fits" }

    /// From the person's home, as storage writes them.
    func home(_ relative: String) -> String { "\(workdir)/\(relative)" }
}

/// What the package's runner reads (`runs/<id>/request.json`): an
/// analysis's call, with each source as the spectrum the viewer reads —
/// one reader, so what is fitted is what the person sees.
struct AnalysisRunRequest: Encodable, Equatable {
    var command = "run"
    let analysis: String
    let version: String
    let runID: String
    /// `~/` and the run folder's workdir.
    let workdir: String
    let result: String
    let inputs: [Input]
    let band: AnalysisBand?
    let parameters: [String: JSONValue]
    /// Verbinal's package folder for the image (D16), once 2.4 installs into it.
    let packagesFolder: String?
    /// Check the environment first, in this same request (`check.json`).
    let check: Bool?
    /// A CADC data file for the check to ask for.
    let dataURL: String?

    /// One source as the recipe reads it (plan 55 2.10): `kind` says how —
    /// a spectrum or photometry from its `table`, an image from its `file`
    /// (in the person's home, `~/…`, or sent with the run) or its `url`
    /// (CADC's, fetched once into the project's `cache/`).
    struct Input: Encodable, Equatable {
        let kind: String
        let identity: String
        let name: String
        let choice: String?
        let checksum: String?
        /// The spectrum or photometry, as ECSV with its units, from `workdir`.
        var table: String?
        var spectralUnit: String?
        var fluxUnit: String?
        var medium: String?
        var points: Int?
        var file: String?
        var url: String?

        static func spectrum(_ input: AnalysisInput, table: String, spectralUnit: String, fluxUnit: String,
                             medium: String, points: Int) -> Input {
            Input(kind: "spectrum", identity: input.identity, name: input.name, choice: input.choice, checksum: input.checksum,
                  table: table, spectralUnit: spectralUnit, fluxUnit: fluxUnit, medium: medium, points: points)
        }

        static func photometry(_ input: AnalysisInput, table: String, spectralUnit: String, fluxUnit: String,
                               points: Int) -> Input {
            Input(kind: "photometry", identity: input.identity, name: input.name, choice: nil, checksum: input.checksum,
                  table: table, spectralUnit: spectralUnit, fluxUnit: fluxUnit, points: points)
        }

        static func image(_ input: AnalysisInput, file: String?, url: String?) -> Input {
            Input(kind: "image", identity: input.identity, name: input.name, choice: nil, checksum: input.checksum,
                  file: file, url: url)
        }
    }

    /// `parameters` as the recipe takes them — those in a spectral unit
    /// converted to the data's — else the call's as given.
    init(call: AnalysisCall, folder: AnalysisRunFolder, inputs: [Input], parameters: [String: JSONValue]? = nil,
         packagesFolder: String? = nil, check: Bool = false, dataURL: String? = nil) {
        analysis = call.descriptor.id
        version = call.descriptor.version
        runID = call.runID
        workdir = "~/\(folder.workdir)"
        result = folder.result
        self.inputs = inputs
        band = call.band
        self.parameters = parameters ?? call.parameters
        self.packagesFolder = packagesFolder
        self.check = check ? true : nil
        self.dataURL = check ? dataURL : nil
    }

    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// The code sent: what it writes kept the person's alone, the package
    /// on the path, then its runner on this request. Paths are the person's
    /// home's, quoted as JSON, which Python reads as its own string literals.
    ///
    /// A session writes files anyone may read unless told otherwise, and
    /// storage shows them public (found live, 2026-11-09: a run's
    /// `result.json` and `products/` were, its request and record, written
    /// through storage, were not) — hence the umask.
    static func stub(package: String, request: String) -> String {
        """
        import os, sys
        os.umask(0o077)
        sys.path.insert(0, os.path.expanduser(\(literal("~/\(package)"))))
        import verbinal_analysis
        sys.exit(verbinal_analysis.main(os.path.expanduser(\(literal("~/\(request)")))))
        """
    }

    static func literal(_ text: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        return (try? encoder.encode(text)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
    }
}
