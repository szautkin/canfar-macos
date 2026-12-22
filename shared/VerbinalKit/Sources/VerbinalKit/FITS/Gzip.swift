// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import zlib

/// gzip (RFC 1952), which archives keep some files in: CADC keeps the
/// ESPaDOnS product `1941103i.fits` of 2016 gzip-compressed under that name,
/// and catalogues it as `application/fits` (QA 76 V2). Every viewer reads a
/// file's bytes through `mapped`: a gzip is uncompressed once, into a copy
/// among the app's temporary files, and the copy is mapped. A large file
/// never has to fit in memory, and the file itself is never changed.
public enum Gzip {
    /// Why a gzip was not uncompressed.
    public enum Problem: LocalizedError, Equatable {
        /// A member's check failed, or the file ends inside one.
        case damaged(String)
        /// More than `FITSLimits.maxFileSize` uncompressed.
        case tooLarge(String)

        public var errorDescription: String? {
            switch self {
            case .damaged(let name): return "\(name) is gzip-compressed, but its data is damaged or cut short: download it again"
            case .tooLarge(let name): return "\(name) is more than 4 GB uncompressed, more than Verbinal opens"
            }
        }
    }

    /// Whether `data` starts as a gzip does, 1f 8b, whatever its name.
    public static func holds(_ data: Data) -> Bool {
        data.count >= 2 && data[data.startIndex] == 0x1f && data[data.startIndex + 1] == 0x8b
    }

    /// Whether `name` is a gzip's by its name (`.gz`).
    public static func named(_ name: String) -> Bool { name.lowercased().hasSuffix(".gz") }

    /// The name of what a gzip holds: `x.fits.gz` is `x.fits`; any other as it is.
    public static func inner(_ name: String) -> String { named(name) ? String(name.dropLast(3)) : name }

    /// The bytes of the file at `url`, mapped: a gzip's uncompressed, from
    /// its copy (made the first time, for the file's path, size and date).
    public static func mapped(_ url: URL, limit: Int = FITSLimits.maxFileSize) throws -> Data {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard holds(data) else { return data }
        func uncompressed() throws -> Data {
            try Data(contentsOf: try copy(of: url, data: data, limit: limit), options: .mappedIfSafe)
        }
        do {
            return try uncompressed()
        } catch CocoaError.fileReadNoSuchFile {
            // Cleared by another read between being found and being mapped.
            return try uncompressed()
        }
    }

    /// As much of a gzip's start as `data` holds, at most `limit` bytes: a
    /// file's headers, from the first bytes of a gzip read where it is.
    public static func start(of data: Data, name: String, limit: Int) -> Data {
        var out = Data()
        try? inflate(data, name: name, limit: limit) { out.append($0) }
        return out
    }

    /// Every member of the gzip `data`, uncompressed, at most `limit` bytes.
    public static func inflated(_ data: Data, name: String, limit: Int = FITSLimits.maxFileSize) throws -> Data {
        var out = Data()
        try inflate(data, name: name, limit: limit) { out.append($0) }
        return out
    }

    // MARK: - The copies

    /// Where the copies are kept: the app's temporary files.
    static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Verbinal-gunzip", isDirectory: true)
    /// A copy not read for this long goes when another is made.
    static let keptFor: TimeInterval = 3 * 86_400
    /// The most the copies may take together; past it the least lately read go.
    static let keptBytes = 4 * FITSLimits.maxFileSize

    /// The uncompressed copy of `url`, whose bytes are `data`.
    static func copy(of url: URL, data: Data, limit: Int, in folder: URL = folder) throws -> URL {
        let files = FileManager.default
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let key = fnv1a("\(url.standardizedFileURL.path)|\(data.count)|\(date?.timeIntervalSince1970 ?? 0)")
        let copy = folder.appendingPathComponent("\(key)-\(inner(url.lastPathComponent))")
        if files.fileExists(atPath: copy.path) {
            try? files.setAttributes([.modificationDate: Date()], ofItemAtPath: copy.path)
            return copy
        }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        removeUnread(in: folder)
        let partial = folder.appendingPathComponent(".\(UUID().uuidString).partial")
        guard files.createFile(atPath: partial.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        do {
            let handle = try FileHandle(forWritingTo: partial)
            defer { try? handle.close() }
            try inflate(data, name: url.lastPathComponent, limit: limit) { try handle.write(contentsOf: $0) }
            // A write that fails only here would leave a short copy kept.
            try handle.close()
        } catch {
            try? files.removeItem(at: partial)
            throw error
        }
        do {
            try files.moveItem(at: partial, to: copy)
        } catch {
            // Another read of the file made it first: the same bytes.
            try? files.removeItem(at: partial)
            guard files.fileExists(atPath: copy.path) else { throw error }
        }
        return copy
    }

    /// Removes the copies not read for `keptFor`, then the oldest of the rest
    /// while they take more than `maxBytes`. One mapped still stays readable
    /// to whoever maps it.
    static func removeUnread(in folder: URL, now: Date = Date(), maxBytes: Int = keptBytes) {
        let files = FileManager.default
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        guard let copies = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)) else { return }
        var kept: [(url: URL, date: Date, size: Int)] = []
        for copy in copies {
            let values = try? copy.resourceValues(forKeys: keys)
            let date = values?.contentModificationDate ?? now
            if now.timeIntervalSince(date) > keptFor {
                try? files.removeItem(at: copy)
            } else if copy.pathExtension != "partial" {  // being written
                kept.append((copy, date, values?.fileSize ?? 0))
            }
        }
        var total = 0
        for copy in kept.sorted(by: { $0.date > $1.date }) {
            total += copy.size
            if total > maxBytes { try? files.removeItem(at: copy.url) }
        }
    }

    /// FNV-1a, 64 bits, in hex: the same name for a copy on every launch.
    static func fnv1a(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return String(hash, radix: 16)
    }

    // MARK: - Uncompressing

    /// `data`, each gzip member in turn, uncompressed into `write` a chunk at
    /// a time, zlib checking each member's CRC and length. What follows the
    /// last member and is no member is padding, as gzip takes it. Past
    /// `limit`, what fits is written and `tooLarge` thrown.
    static func inflate(_ data: Data, name: String, limit: Int, into write: (Data) throws -> Void) throws {
        var stream = z_stream()
        // 16 + the largest window: a gzip header and trailer, not zlib's.
        guard inflateInit2_(&stream, MAX_WBITS + 16, zlibVersion(), Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw Problem.damaged(name)
        }
        defer { inflateEnd(&stream) }
        let chunk = 1 << 20
        var out = Data(count: chunk)
        var total = 0
        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: Bytef.self) else { throw Problem.damaged(name) }
            var fed = 0
            while true {
                if stream.avail_in == 0, fed < raw.count {
                    // zlib counts its input in 32 bits.
                    let size = min(raw.count - fed, 1 << 30)
                    stream.next_in = UnsafeMutablePointer(mutating: base + fed)
                    stream.avail_in = uInt(size)
                    fed += size
                }
                var status = Z_OK
                let produced = out.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) -> Int in
                    stream.next_out = buffer.baseAddress?.assumingMemoryBound(to: Bytef.self)
                    stream.avail_out = uInt(chunk)
                    status = zlib.inflate(&stream, Z_NO_FLUSH)
                    return chunk - Int(stream.avail_out)
                }
                if produced > 0 {
                    total += produced
                    if total > limit {
                        try write(out.prefix(produced - (total - limit)))
                        throw Problem.tooLarge(name)
                    }
                    try write(out.prefix(produced))
                }
                let left = Int(stream.avail_in) + (raw.count - fed)
                switch status {
                case Z_STREAM_END:
                    let next = raw.count - left
                    guard left >= 2, raw[next] == 0x1f, raw[next + 1] == 0x8b else { return }
                    guard inflateReset(&stream) == Z_OK else { throw Problem.damaged(name) }
                case Z_OK, Z_BUF_ERROR:
                    // Everything read, room left, and the member not ended: cut short.
                    if left == 0, produced < chunk { throw Problem.damaged(name) }
                default:
                    throw Problem.damaged(name)
                }
            }
        }
    }
}
