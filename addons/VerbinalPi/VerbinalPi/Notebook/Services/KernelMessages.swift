// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// The kernel's answer to one request.
struct KernelResult: Sendable {
    var outputs: [CellOutput]
    /// The same outputs as nbformat dictionaries (a JSON array), for saving.
    var nbOutputs: Data
    var succeeded: Bool
}

/// Cell outputs in the shape a `.ipynb` file holds them.
enum NotebookOutput {
    /// Text of a value nbformat writes as one string or as a list of lines.
    static func text(_ value: Any?) -> String {
        (value as? String) ?? (value as? [String])?.joined() ?? ""
    }

    /// A harness message as an nbformat output; `nil` for status and replies.
    static func fromKernel(_ message: [String: Any]) -> [String: Any]? {
        let data = message["data"] as? [String: Any] ?? [:]
        switch message["type"] as? String {
        case "stream":
            return ["output_type": "stream", "name": message["name"] as? String ?? "stdout",
                    "text": NotebookParser.splitSourceLines(message["text"] as? String ?? "")]
        case "execute_result":
            return ["output_type": "execute_result", "data": data, "metadata": [String: Any](),
                    "execution_count": message["exec_count"] as? Int ?? NSNull() as Any]
        case "display_data":
            return ["output_type": "display_data", "data": data, "metadata": [String: Any]()]
        case "error":
            let traceback = (message["traceback"] as? [String] ?? []).joined()
            return ["output_type": "error", "ename": message["ename"] as? String ?? "Error",
                    "evalue": message["evalue"] as? String ?? "",
                    "traceback": traceback.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)]
        default:
            return nil
        }
    }

    /// What the cell shows for an nbformat output.
    static func display(_ output: [String: Any]) -> CellOutput? {
        let data = output["data"] as? [String: Any] ?? [:]
        switch output["output_type"] as? String {
        case "stream":
            let name = output["name"] as? String ?? "stdout"
            return CellOutput(type: name == "stderr" ? .stderr : .stdout, text: text(output["text"]), imageBase64: nil)
        case "execute_result":
            return CellOutput(type: .result, text: text(data["text/plain"]), imageBase64: nil)
        case "display_data":
            if data["image/png"] != nil {
                return CellOutput(type: .image, text: "", imageBase64: text(data["image/png"]))
            }
            if data["text/html"] != nil {
                return CellOutput(type: .html, text: text(data["text/html"]), imageBase64: nil)
            }
            return CellOutput(type: .result, text: text(data["text/plain"]), imageBase64: nil)
        case "error":
            let traceback = (output["traceback"] as? [String])?.joined(separator: "\n") ?? ""
            let summary = "\(output["ename"] as? String ?? "Error"): \(output["evalue"] as? String ?? "")"
            return CellOutput(type: .error, text: traceback.isEmpty ? summary : traceback, imageBase64: nil)
        default:
            return nil
        }
    }

    /// An output for a `CellOutput` that has no saved form of its own.
    static func saved(_ output: CellOutput, executionCount: Int?) -> [String: Any] {
        let lines = NotebookParser.splitSourceLines(output.text)
        let metadata = [String: Any]()
        switch output.type {
        case .stdout, .stderr:
            return ["output_type": "stream", "name": output.type == .stderr ? "stderr" : "stdout", "text": lines]
        case .result:
            return ["output_type": "execute_result", "data": ["text/plain": lines], "metadata": metadata,
                    "execution_count": executionCount ?? NSNull() as Any]
        case .image:
            return ["output_type": "display_data", "data": ["image/png": output.imageBase64 ?? ""], "metadata": metadata]
        case .html:
            return ["output_type": "display_data", "data": ["text/html": lines], "metadata": metadata]
        case .error:
            return ["output_type": "error", "ename": "Error", "evalue": "",
                    "traceback": output.text.components(separatedBy: "\n")]
        }
    }
}

/// Splits the harness's stdout into lines and batches them at each boundary line.
struct KernelOutputAssembler {
    static let sentinel = "\u{04}__CANFAR_EXEC_BOUNDARY__\u{04}"

    private var buffer = Data()
    private var messages: [[String: Any]] = []

    /// The batches this chunk completes.
    mutating func append(_ chunk: Data) -> [KernelResult] {
        // What was already buffered holds no newline.
        var search = buffer.count
        buffer.append(chunk)
        var results: [KernelResult] = []
        var start = 0
        while search < buffer.count,
              let newline = buffer[(buffer.startIndex + search)...].firstIndex(of: UInt8(ascii: "\n")) {
            let end = newline - buffer.startIndex
            let line = buffer[(buffer.startIndex + start)..<newline]
            start = end + 1
            search = start
            guard let text = String(data: line, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { continue }
            if text.contains(Self.sentinel) {
                results.append(takeResult())
            } else if let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] {
                messages.append(json)
            }
        }
        if start > 0 { buffer = Data(buffer.dropFirst(start)) }
        return results
    }

    private mutating func takeResult() -> KernelResult {
        let saved = messages.compactMap(NotebookOutput.fromKernel)
        let succeeded = !messages.contains { $0["type"] as? String == "execute_reply" && $0["success"] as? Bool == false }
        messages = []
        let data = (try? JSONSerialization.data(withJSONObject: saved)) ?? Data("[]".utf8)
        return KernelResult(outputs: saved.compactMap(NotebookOutput.display), nbOutputs: data, succeeded: succeeded)
    }
}
