// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import AppKit

/// Reports the window a view is in.
private struct WindowReader: NSViewRepresentable {
    let found: (NSWindow?) -> Void

    final class Probe: NSView {
        var found: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let window = self.window
            DispatchQueue.main.async { [found] in found?(window) }
        }
    }

    func makeNSView(context: Context) -> Probe {
        let view = Probe()
        view.found = found
        return view
    }

    func updateNSView(_ view: Probe, context: Context) { view.found = found }
}

// MARK: - Single Notebook View

struct NotebookView: View {
    @Bindable var model: NotebookModel
    var tabHost: NotebookTabHostModel
    @State private var keyMonitor: Any?
    @State private var pendingDeleteTime: Date?
    @State private var window: NSWindow?

    var body: some View {
        VStack(spacing: 0) {
            notebookToolbar
            Divider()
            cellListView
        }
        .background(WindowReader { window = $0 })
        .onAppear { installKeyMonitor() }
        .onDisappear { removeKeyMonitor() }
        .alert("Missing Python Packages", isPresented: $model.showDependencyAlert) {
            Button("Install") { Task { await model.installMissingPackages() } }
            Button("Skip", role: .cancel) { model.missingPackages = [] }
        } message: {
            Text("The following packages are needed:\n\(model.missingPackages.joined(separator: ", "))\n\nInstall them via pip?")
        }
    }

    // MARK: - Keyboard Handler

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Only keys typed in this notebook's window, with no panel or sheet over it.
            guard let window, event.window === window, window.attachedSheet == nil,
                  NSApp.modalWindow == nil else { return event }

            let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])

            // Shift+Return runs the cell, in either mode.
            if event.keyCode == 36 && modifiers == .shift {
                guard !cannotRun else { return nil }
                model.isEditMode = false
                window.makeFirstResponder(nil)
                Task { await model.runSelectedAndAdvance() }
                return nil
            }

            // In command mode Cmd+Z and Shift+Cmd+Z undo cell changes.
            if !model.isEditMode, !(window.firstResponder is NSText),
               event.charactersIgnoringModifiers?.lowercased() == "z",
               modifiers == .command || modifiers == [.command, .shift] {
                if modifiers.contains(.shift) { model.redo() } else { model.undo() }
                return nil
            }

            // Pass through Cmd/Option combos — system shortcuts
            guard modifiers.intersection([.command, .option]).isEmpty else { return event }

            // Edit mode: only handle Escape
            if model.isEditMode {
                if event.keyCode == 53 { // Escape
                    model.isEditMode = false
                    window.makeFirstResponder(nil)
                    return nil
                }
                return event
            }

            // Command mode: typing in a text field is not a command.
            guard model.selectedCellId != nil, !(window.firstResponder is NSText) else { return event }
            let chars = event.charactersIgnoringModifiers ?? ""

            switch chars {
            case "a": model.addCellAbove(); return nil
            case "b": model.addCellBelow(); return nil
            case "y": model.changeCellType(.code); return nil
            case "m": model.changeCellType(.markdown); return nil
            case "c": model.copyCell(); return nil
            case "v": model.pasteCell(); return nil
            case "o": model.toggleOutputCollapse(); return nil
            case "d":
                let now = Date()
                if let prev = pendingDeleteTime, now.timeIntervalSince(prev) < 0.5 {
                    model.deleteSelectedCell()
                    pendingDeleteTime = nil
                } else {
                    pendingDeleteTime = now
                }
                return nil
            case "\r": // Enter → edit mode
                model.isEditMode = true
                return nil
            default:
                break
            }

            // Arrow keys
            if event.keyCode == 126 || chars == "k" { model.selectPreviousCell(); return nil } // Up
            if event.keyCode == 125 || chars == "j" { model.selectNextCell(); return nil } // Down

            return event
        }
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    // MARK: - Toolbar

    /// Running is refused while a cell runs or the kernel is starting.
    private var cannotRun: Bool {
        model.kernelState == .busy || model.kernelState == .starting
    }

    private var notebookToolbar: some View {
        HStack(spacing: 6) {
            // Kernel indicator
            Circle()
                .fill(kernelColor)
                .frame(width: 8, height: 8)
            Text(kernelLabel)
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider().frame(height: 16)

            // File operations
            Button {
                do { try tabHost.openWithPicker() }
                catch { model.errorMessage = error.localizedDescription }
            } label: {
                Image(systemName: "doc.badge.plus")
            }
            .buttonStyle(.borderless)
            .help("Open file (Cmd+O)")
            .keyboardShortcut("o", modifiers: .command)

            Button {
                do { try model.saveFile() }
                catch { model.errorMessage = error.localizedDescription }
            } label: {
                Image(systemName: "square.and.arrow.down")
            }
            .buttonStyle(.borderless)
            .help("Save (Cmd+S)")
            .keyboardShortcut("s", modifiers: .command)

            Divider().frame(height: 16)

            // Run controls
            Button { Task { await model.runSelectedAndAdvance() } } label: {
                Image(systemName: "play.fill")
            }
            .buttonStyle(.borderless)
            .help("Run cell (Shift+Return)")
            .disabled(cannotRun)

            Button { Task { await model.runAllCells() } } label: {
                Image(systemName: "forward.fill")
            }
            .buttonStyle(.borderless)
            .help("Run all cells")
            .disabled(cannotRun)

            Divider().frame(height: 16)

            // Cell operations
            Button { model.addCellBelow(type: .code) } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(.borderless)
            .help("Add code cell below (B)")

            Button { model.clearAllOutputs() } label: {
                Image(systemName: "eraser")
            }
            .buttonStyle(.borderless)
            .help("Clear all outputs")

            Spacer()

            if model.isInstallingPackages {
                HStack(spacing: 4) {
                    ProgressView().scaleEffect(0.5)
                    Text(model.installStatusMessage ?? "Installing...")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            } else if let status = model.installStatusMessage {
                Label(status, systemImage: model.installFailed ? "exclamationmark.triangle" : "checkmark.circle")
                    .font(.caption2)
                    .foregroundStyle(model.installFailed ? .red : .green)
            }

            if let error = model.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(1)
            }

            if model.isDirty {
                Text("Modified")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            if model.isKernelRunning {
                Button("Restart") { Task { await model.restartKernel() } }
                    .font(.caption2).buttonStyle(.bordered).controlSize(.mini)
            } else {
                Button("Start") { Task { await model.startKernel() } }
                    .font(.caption2).buttonStyle(.borderedProminent).controlSize(.mini)
                    .disabled(model.kernelState == .starting)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }

    // MARK: - Cell List

    private var cellListView: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(model.cells) { cell in
                    NotebookCellView(cell: cell, model: model)
                }
            }
            .padding()
        }
    }

    private var kernelColor: Color {
        switch model.kernelState {
        case .idle: return .green
        case .busy: return .orange
        case .starting: return .yellow
        case .stopped: return .secondary
        case .error: return .red
        }
    }

    private var kernelLabel: String {
        switch model.kernelState {
        case .idle: return "Idle"
        case .busy: return "Busy"
        case .starting: return "Starting..."
        case .stopped: return "Stopped"
        case .error: return "Error"
        }
    }
}
