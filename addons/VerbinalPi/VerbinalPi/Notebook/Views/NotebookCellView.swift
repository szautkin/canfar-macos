// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import AppKit

/// Decoded images and styled text, so a body pass does not do the work again.
@MainActor
enum NotebookRenderCache {
    private final class Box {
        let value: Any
        init(_ value: Any) { self.value = value }
    }

    private static let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.countLimit = 500
        return cache
    }()

    /// The value under `key`, made once. `key` names both the content and the kind.
    static func value<T>(_ key: String, make: () -> T) -> T {
        if let box = cache.object(forKey: key as NSString), let value = box.value as? T { return value }
        let value = make()
        cache.setObject(Box(value), forKey: key as NSString)
        return value
    }

    static func image(for output: CellOutput) -> NSImage? {
        value("image:\(output.id)") {
            output.imageBase64
                .flatMap { Data(base64Encoded: $0, options: .ignoreUnknownCharacters) }
                .flatMap(NSImage.init(data:))
        }
    }

    static func highlighted(_ source: String) -> AttributedString {
        value("python:\(source)") {
            let text = NSMutableAttributedString(string: source)
            PythonHighlighter.highlight(text)
            return AttributedString(text)
        }
    }

    static func markdown(_ source: String) -> AttributedString {
        value("markdown:\(source)") {
            (try? AttributedString(markdown: source, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                ?? AttributedString(source)
        }
    }
}

// MARK: - Cell View

struct NotebookCellView: View {
    @Bindable var cell: NotebookCell
    var model: NotebookModel

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            // Left gutter — execution label + run button
            VStack(spacing: 2) {
                Text(cell.executionLabel)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)

                if cell.cellType == .code {
                    Button { Task { await model.runCell(cell) } } label: {
                        Image(systemName: "play.fill").font(.caption2)
                    }
                    .buttonStyle(.borderless)
                    .disabled(model.kernelState == .busy || model.kernelState == .starting)
                } else {
                    Image(systemName: "text.quote")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: 44)
            .padding(.top, 6)

            // Right content — source + outputs
            VStack(alignment: .leading, spacing: 0) {
                // Dual-view: edit mode shows editor, command mode shows rendered
                let isThisCellEditing = model.selectedCellId == cell.id && model.isEditMode

                if cell.cellType == .markdown && !isThisCellEditing {
                    // Rendered markdown
                    Text(NotebookRenderCache.markdown(cell.source))
                        .font(.caption)
                        .textSelection(.enabled)
                        .frame(minHeight: 30, maxHeight: 300, alignment: .topLeading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                        .onTapGesture {
                            model.selectedCellId = cell.id
                            model.isEditMode = true
                        }
                } else if cell.cellType == .code && !isThisCellEditing {
                    // Syntax-highlighted read-only view (command mode)
                    Text(NotebookRenderCache.highlighted(cell.source))
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                        .frame(minHeight: 30, maxHeight: 300)
                        .onTapGesture {
                            model.selectedCellId = cell.id
                            model.isEditMode = true
                        }
                } else {
                    // Editable (edit mode)
                    if cell.cellType == .code {
                        PythonTextEditor(text: $cell.source)
                            .frame(minHeight: 36, maxHeight: 300)
                            .onChange(of: cell.source) { _, _ in model.isDirty = true }
                    } else {
                        TextEditor(text: $cell.source)
                            .font(.system(.caption, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 36, maxHeight: 300)
                            .onChange(of: cell.source) { _, _ in model.isDirty = true }
                    }
                }

                // Outputs
                if !cell.outputs.isEmpty && !cell.isOutputCollapsed {
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(cell.outputs) { output in
                            outputView(output)
                        }
                    }
                    .padding(.vertical, 4)
                } else if cell.isOutputCollapsed && !cell.outputs.isEmpty {
                    Button { cell.isOutputCollapsed = false } label: {
                        Text("Output collapsed (\(cell.outputs.count) items)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 2)
                }

                if cell.isExecuting {
                    ProgressView().scaleEffect(0.6).padding(.bottom, 2)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(model.selectedCellId == cell.id ? Color.accentColor.opacity(0.05) : .clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(
                    model.selectedCellId == cell.id
                        ? (model.isEditMode ? Color.green.opacity(0.5) : Color.accentColor.opacity(0.4))
                        : Color.secondary.opacity(0.15),
                    lineWidth: 1
                )
        )
    }

    @ViewBuilder
    private func outputView(_ output: CellOutput) -> some View {
        switch output.type {
        case .stdout:
            Text(output.text)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
        case .stderr:
            Text(output.text)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.orange)
                .textSelection(.enabled)
        case .result:
            Text(output.text)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.blue)
                .textSelection(.enabled)
        case .error:
            Text(NotebookRenderCache.value("ansi:\(output.id)") {
                AttributedString(AnsiColorParser.parse(output.text))
            })
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
        case .image:
            if let image = NotebookRenderCache.image(for: output) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 400)
            }
        case .html:
            Text(NotebookRenderCache.value("html:\(output.id)") { SimpleHtmlRenderer.render(output.text) })
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
        }
    }
}
