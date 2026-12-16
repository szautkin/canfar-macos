// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import OracleKit
@testable import MCPCore

/// Plan 95 O5: the wire. What one end frames, the other reads back.
final class FramingOracleTests: XCTestCase {

    static let f1 = OracleLaw(
        "O5 F1",
        "For every list of payloads and every split of the stream into chunks, the decoder gives back the payloads, in "
            + "order — an empty one too, as an empty line — whichever line end a peer writes, LF or CR LF.",
        authority: "FrameCodec: \"Encoding is a one-shot pure function. Decoding is streaming: the caller feeds chunks of "
            + "bytes as they arrive and receives complete payloads\", and \"tolerate \\r\\n line endings\"; plan 95 D28",
        limits: ["A newline-delimited payload holds no newline, and does not end in a carriage return, which the decoder "
                 + "takes as a \\r\\n line end: JSON-RPC's compact JSON does neither."])

    struct Stream: CustomStringConvertible {
        let mode: FrameCodec.Mode
        let payloads: [Data]
        let chunks: [Int]
        /// A peer that ends its lines with CR LF.
        var crlf = false
        var description: String {
            "\(mode == .ndjson ? "ndjson" : "Content-Length")\(crlf ? ", CR LF" : ""): "
                + "\(payloads.map { String(decoding: $0, as: UTF8.self).debugDescription }) in chunks of \(chunks)"
        }
    }

    static let streams: Gen<Stream> = Gen<Bool>.bool.flatMap { lines in
        let alphabet = lines ? "{}[]\":,ab 01\r\u{00E9}\u{1F600}" : "{}[]\":,ab 01\r\n\u{00E9}\u{1F600}"
        return Gen<String>.string(from: alphabet, 0...12).map { text -> Data in
            var bytes = Data(text.utf8)
            // A line's payload never ends in a carriage return (the limit).
            if lines, bytes.last == 0x0D { bytes.append(0x7D) }
            return bytes
        }.array(0...6).flatMap { payloads in
            Gen<Int>.int(1...9).array(0...30).flatMap { chunks in
                Gen<Bool>.bool.map { crlf in
                    Stream(mode: lines ? .ndjson : .contentLength, payloads: payloads, chunks: chunks, crlf: lines && crlf)
                }
            }
        }
    }

    func testF1TheDecoderGivesBackThePayloadsInOrder() async {
        let cases = [
            OracleCase<Stream>("an empty line between two", Stream(mode: .ndjson, payloads: [Data("{}".utf8), Data(), Data("[]".utf8)],
                                                                    chunks: [1, 1, 1])),
            OracleCase("a header split across chunks, a body holding a header's words",
                       Stream(mode: .contentLength, payloads: [Data("Content-Length: 3\r\n\r\nabc".utf8), Data()], chunks: [3, 15, 1])),
            OracleCase("an emoji split between chunks", Stream(mode: .ndjson, payloads: [Data("\u{1F600}".utf8)], chunks: [1, 2])),
            // Found by the gap check: no history wrote CR LF, so the decoder's tolerance of it went unseen.
            OracleCase("CR LF line ends, split between CR and LF",
                       Stream(mode: .ndjson, payloads: [Data("{}".utf8), Data("[]".utf8)], chunks: [3, 4], crlf: true)),
        ]
        await Oracle.run(Self.f1, in: self, histories: Self.streams, cases: cases, runs: 2000, describe: \.description) { stream, _ in
            try Oracle.check(try Self.decode(stream), stream.payloads, "The payloads read back")
        }
    }

    /// The stream, framed and fed to a decoder in its chunks.
    static func decode(_ stream: Stream) throws -> [Data] {
        let wire = stream.payloads.reduce(into: Data()) { wire, payload in
            var frame = FrameCodec.encode(payload, mode: stream.mode)
            if stream.crlf { frame.insert(0x0D, at: frame.index(before: frame.endIndex)) }
            wire.append(frame)
        }
        let decoder = FrameCodec.Decoder(mode: stream.mode)
        var read: [Data] = []
        var at = wire.startIndex
        for size in stream.chunks where at < wire.endIndex {
            let end = min(at + size, wire.endIndex)
            read += try decoder.feed(wire.subdata(in: at..<end))
            at = end
        }
        if at < wire.endIndex { read += try decoder.feed(wire.subdata(in: at..<wire.endIndex)) }
        return read
    }

    func testF1ChecksRejectWrongAnswers() {
        Oracle.calibrate("F1: an empty payload dropped") {
            try Oracle.check([Data("{}".utf8)], [Data("{}".utf8), Data()], "The payloads read back")
        }
        Oracle.calibrate("F1: two payloads swapped") {
            try Oracle.check([Data("b".utf8), Data("a".utf8)], [Data("a".utf8), Data("b".utf8)], "The payloads read back")
        }
    }
}
