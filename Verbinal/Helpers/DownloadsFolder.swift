// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 95's oracle O2 (GateOracleTests, NewFilesOracleTests): read docs/oracles.md before changing it.

import Foundation
import os

/// The person's download folder — where files land that nobody chose a
/// place for (an observation's files, an assistant's downloads, a cutout's
/// companions, an export) — the one place that says where it is. It is
/// `~/Downloads` until the person chooses another (plan 34 F,
/// `DownloadFolderSetting`).
///
/// In the sandbox, FileManager names the container's Downloads, a link to
/// `~/Downloads` (the `files.downloads.read-write` entitlement): the same
/// folder by another path, so figure exports read as landing somewhere
/// else than downloads (plan 19 F2, QA L9). Every path here is resolved.
enum DownloadsFolder {

    /// The download folder: the one the person chose, while it is there,
    /// else `~/Downloads`.
    static var url: URL { chosen.withLock { $0 } ?? system }

    /// `~/Downloads`, as the person knows it.
    static var system: URL {
        ((try? FileManager.default.url(for: .downloadsDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true))
            .resolvingSymlinksInPath()
    }

    /// The folder the person chose, opened for the app's run; nil for
    /// `~/Downloads`. Set by `DownloadFolderSetting` alone.
    static let chosen = OSAllocatedUnfairLock<URL?>(initialState: nil)

    /// `<folder>/<stem>-<yyyyMMdd-HHmmss>.<ext>`, for an export; one of that
    /// second there already, with "-2", "-3", … after it.
    static func timestampedURL(stem: String, ext: String, at date: Date = Date()) -> URL {
        unused(url.appendingPathComponent("\(stem)-\(SharedFormatters.fileNameStamp.string(from: date)).\(ext)"))
    }

    /// `url`, or — a file or folder of that name there already — the name
    /// with "-2", "-3", … before its extension: a new file, never over one
    /// (ChangeKind.filesOnMac). Two exports of one second, or one minute,
    /// shared a name, and the second was written over the first (plan 95
    /// O2 G2, P7).
    static func unused(_ url: URL) -> URL {
        let folder = url.deletingLastPathComponent()
        let name = unusedName(url.lastPathComponent) { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }
        return folder.appendingPathComponent(name, isDirectory: url.hasDirectoryPath)
    }

    /// `name`, or the first of `name-2`, `name-3`, … (before its extension)
    /// that is not `taken`.
    static func unusedName(_ name: String, taken: (String) -> Bool) -> String {
        guard taken(name) else { return name }
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        var n = 2
        while true {
            let candidate = ext.isEmpty ? "\(stem)-\(n)" : "\(stem)-\(n).\(ext)"
            if !taken(candidate) { return candidate }
            n += 1
        }
    }

    /// A path kept before, as the person knows it: through the container's
    /// link, `~/Downloads/…`; any other path as it is.
    static func displayPath(_ path: String) -> String {
        path.isEmpty ? path : URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    }

    /// Moves `file` into `folder` (default the download folder) as `name`;
    /// a file of that name already there is kept, and this one gets a
    /// timestamp — and "-2" after it, when one of that second is there too.
    static func move(_ file: URL, named name: String, into folder: URL? = nil) throws -> URL {
        let dir = folder ?? url
        var target = dir.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: target.path) {
            let base = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
            target = unused(dir.appendingPathComponent(ext.isEmpty ? "\(base)-\(stamp)" : "\(base)-\(stamp).\(ext)"))
        }
        try FileManager.default.moveItem(at: file, to: target)
        return target
    }
}
