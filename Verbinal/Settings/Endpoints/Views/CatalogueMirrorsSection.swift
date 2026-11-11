// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import SwiftUI
import VerbinalKit

/// Settings ▸ Endpoints ▸ Catalogues (plan 58): the VizieR and Sesame
/// mirrors, in the order a cone search asks them, each with what it offers
/// and how it has been answering. The person reorders them, switches them,
/// adds their own, and checks them.
struct CatalogueMirrorsSection: View {
    @Environment(AppState.self) private var appState
    @State private var adding = false
    @State private var checking = false
    /// Each mirror's last check: "Answered in 0.5 s", or why not.
    @State private var checked: [String: (ok: Bool, words: String)] = [:]
    @State private var removing: CatalogueMirror?

    private var store: CatalogueMirrorStore { appState.catalogueMirrors }

    var body: some View {
        Section {
            TimelineView(.periodic(from: .now, by: 15)) { _ in
                ForEach(Array(store.mirrors.enumerated()), id: \.element.id) { index, mirror in
                    row(mirror, index: index)
                }
            }
            HStack {
                Button("Check Now") { check() }
                    .disabled(checking || !store.mirrors.contains { $0.enabled })
                if checking { ProgressView().controlSize(.small) }
                Spacer()
                Button("Add Mirror…") { adding = true }
                    .opens("Add a Catalogue Mirror")
                Button("Restore Defaults") { store.restoreDefaults() }
                    .disabled(store.isDefault)
            }
            .controlSize(.small)
        } header: {
            Text("Catalogues (VizieR and Sesame)")
        } footer: {
            Text("A catalogue search asks these in turn, mirrors that answered lately first, and moves on when one does not answer. CDS is asked through TAP; a mirror without TAP through VizieR's own interface. The answer says which one gave it.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .sheet(isPresented: $adding) { AddMirrorSheet(store: store) }
        .uiPresented("Add a Catalogue Mirror", .sheet, isPresented: $adding)
        .confirmationDialog(removing.map { String(localized: "Remove \($0.name)?") } ?? "",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Remove", role: .destructive) {
                if let removing { store.remove(id: removing.id) }
                removing = nil
            }
        } message: {
            Text("It is removed from this Mac's list. You can add it again.")
        }
        .uiPresented("Remove a Catalogue Mirror?", .confirmation, item: $removing)
    }

    private func row(_ mirror: CatalogueMirror, index: Int) -> some View {
        HStack(spacing: 8) {
            Toggle(isOn: Binding(get: { mirror.enabled }, set: { store.setEnabled($0, id: mirror.id) })) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(mirror.name)
                        ForEach(offers(mirror), id: \.self) { badge($0) }
                    }
                    Text(mirror.place.isEmpty ? (mirror.coneHost ?? "") : "\(mirror.place) · \(mirror.coneHost ?? mirror.sesameHost ?? "")")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(stateWords(mirror))
                        .font(.caption2)
                        .foregroundStyle(stateIsTrouble(mirror) ? .orange : .secondary)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            Spacer()
            Button { store.move(id: mirror.id, by: -1) } label: { Image(systemName: "chevron.up") }
                .help(String(localized: "Ask it earlier"))
                .disabled(index == 0)
            Button { store.move(id: mirror.id, by: 1) } label: { Image(systemName: "chevron.down") }
                .help(String(localized: "Ask it later"))
                .disabled(index == store.mirrors.count - 1)
            if !mirror.builtIn {
                Button { removing = mirror } label: { Image(systemName: "trash") }
                    .help(String(localized: "Remove it from the list"))
            }
        }
        .buttonStyle(.borderless)
    }

    private func offers(_ mirror: CatalogueMirror) -> [String] {
        var said: [String] = []
        if mirror.tap != nil { said.append(String(localized: "TAP")) }
        if mirror.tap == nil, mirror.asu != nil { said.append(String(localized: "Cone")) }
        if mirror.sesame != nil { said.append(String(localized: "Names")) }
        return said
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(Color.secondary.opacity(0.15), in: Capsule())
    }

    /// The last check's words, else what the app's own requests showed.
    private func stateWords(_ mirror: CatalogueMirror) -> String {
        if !mirror.enabled { return String(localized: "Off: not asked") }
        if let checked = checked[mirror.id] { return checked.words }
        switch VizierClient.ledgerState(mirror) {
        case .unknown: return String(localized: "Not asked lately")
        case .answering(let since): return String(localized: "Answering, last at \(since.formatted(date: .omitted, time: .shortened))")
        case .failing(let since): return String(localized: "Not answering since \(since.formatted(date: .omitted, time: .shortened))")
        }
    }

    private func stateIsTrouble(_ mirror: CatalogueMirror) -> Bool {
        if let checked = checked[mirror.id] { return !checked.ok }
        if case .failing = VizierClient.ledgerState(mirror) { return true }
        return false
    }

    /// One known cone on each mirror switched on — Vega in the Bright Star
    /// Catalogue — through the very path a search takes.
    private func check() {
        checking = true
        checked = [:]
        let mirrors = store.mirrors.filter { $0.enabled && ($0.tapSyncURL != nil || $0.asu != nil) }
        Task {
            await withTaskGroup(of: (String, Bool, String).self) { group in
                for mirror in mirrors {
                    group.addTask {
                        let client = VizierClient(tap: TAPClient(), mirrors: { [mirror] })
                        let start = Date()
                        do {
                            let answer = try await client.cone(VizierASU.Cone(
                                catalogue: "V/50/catalog", raDeg: 279.2347, decDeg: 38.7837, radiusDeg: 60 / 3600,
                                raColumn: "RAJ2000", decColumn: "DEJ2000", columns: ["HR", "Name"], maxRec: 5))
                            let seconds = Date().timeIntervalSince(start).formatted(.number.precision(.fractionLength(1)))
                            return answer.rows.isEmpty
                                ? (mirror.id, false, String(localized: "Answered, but without Vega: \(seconds) s"))
                                : (mirror.id, true, String(localized: "Answered in \(seconds) s"))
                        } catch {
                            return (mirror.id, false, String(localized: "Did not answer: \(error.localizedDescription)"))
                        }
                    }
                }
                for await (id, ok, words) in group {
                    await MainActor.run { checked[id] = (ok, words) }
                }
            }
            await MainActor.run { checking = false }
        }
    }
}

/// A mirror of the person's own: its name and VizieR address, and Sesame's
/// if it has one; checked to be HTTPS before it is kept.
private struct AddMirrorSheet: View {
    let store: CatalogueMirrorStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var vizier = ""
    @State private var sesame = ""
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a Catalogue Mirror").font(.headline)
            Form {
                TextField("Name", text: $name, prompt: Text(verbatim: "NAOJ"))
                TextField("VizieR address", text: $vizier, prompt: Text(verbatim: "https://vizier.nao.ac.jp/viz-bin"))
                TextField("Sesame address (optional)", text: $sesame, prompt: Text(verbatim: "https://…/viz-bin/nph-sesame"))
            }
            Text("The address is VizieR's own interface, ending in /viz-bin. It is asked after the mirrors above it.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let problem {
                Text(problem).font(.caption).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                Button("Add") { add() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || vizier.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private func add() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let id = "mine-" + trimmed.lowercased().filter { $0.isLetter || $0.isNumber }
        let address = vizier.trimmingCharacters(in: .whitespaces)
        let names = sesame.trimmingCharacters(in: .whitespaces)
        let mirror = CatalogueMirror(id: id, name: trimmed, place: "", asu: address.hasSuffix("/") ? String(address.dropLast()) : address,
                                     sesame: names.isEmpty ? nil : names)
        guard address.lowercased().hasPrefix("https://"), names.isEmpty || names.lowercased().hasPrefix("https://") else {
            problem = String(localized: "A mirror needs an address that starts with https://.")
            return
        }
        if let problem = store.add(mirror) {
            self.problem = problem
            return
        }
        dismiss()
    }
}
#endif
