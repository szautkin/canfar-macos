// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os.log
import VerbinalKit

/// The person's VizieR and Sesame mirrors, Settings ▸ Endpoints ▸ Catalogues
/// (plan 58): their order, which are on, and the ones they added. Kept on this
/// Mac with the endpoint overrides; a change applies to the next request.
@MainActor
@Observable
final class CatalogueMirrorStore {
    private static let key = "com.codebg.Verbinal.endpoints.catalogueMirrors"
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "CatalogueMirrors")

    private(set) var mirrors: [CatalogueMirror]
    /// What every request reads.
    let live: LiveMirrors

    private let userDefaults: UserDefaults
    private let changes: ChangeLog

    init(userDefaults: UserDefaults = .standard, changes: ChangeLog = .shared, live: LiveMirrors = .shared) {
        self.userDefaults = userDefaults
        self.changes = changes
        var saved: [CatalogueMirror]?
        if let data = userDefaults.data(forKey: Self.key) {
            do {
                saved = try JSONDecoder().decode([CatalogueMirror].self, from: data)
            } catch {
                Self.logger.error("saved mirrors not read, the app's own used: \(error.localizedDescription, privacy: .public)")
            }
        }
        let mirrors = CatalogueMirror.merged(saved: saved)
        self.mirrors = mirrors
        self.live = live
        live.update(mirrors)
    }

    var isDefault: Bool { mirrors == CatalogueMirror.defaults }

    func setEnabled(_ enabled: Bool, id: String) {
        guard let index = mirrors.firstIndex(where: { $0.id == id }), mirrors[index].enabled != enabled else { return }
        var updated = mirrors
        updated[index].enabled = enabled
        persist(updated, "the catalogue mirror \(updated[index].name) \(enabled ? "on" : "off")")
    }

    /// Moves a mirror one place up (−1) or down (+1).
    func move(id: String, by offset: Int) {
        guard let index = mirrors.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard mirrors.indices.contains(target) else { return }
        var updated = mirrors
        updated.swapAt(index, target)
        persist(updated, "the catalogue mirror \(mirrors[index].name) to place \(target + 1)")
    }

    /// Adds the person's own mirror, at the end. Nil when it is taken; the
    /// reason otherwise.
    @discardableResult
    func add(_ mirror: CatalogueMirror) -> String? {
        guard mirror.isUsable else { return String(localized: "A mirror needs an address that starts with https://.") }
        guard !mirrors.contains(where: { $0.id == mirror.id }) else {
            return String(localized: "A mirror of that name is in the list already.")
        }
        persist(mirrors + [mirror], "the catalogue mirror \(mirror.name), \(mirror.asu ?? mirror.tap ?? mirror.sesame ?? "")")
        return nil
    }

    /// Removes a mirror the person added; the app's own are switched off instead.
    func remove(id: String) {
        guard let mirror = mirrors.first(where: { $0.id == id }), !mirror.builtIn else { return }
        persist(mirrors.filter { $0.id != id }, "the catalogue mirror \(mirror.name) removed")
    }

    func restoreDefaults() {
        guard !isDefault else { return }
        persist(CatalogueMirror.defaults, "the catalogue mirrors to the app's own")
    }

    /// The whole list at once, as an assistant's approved proposal gives it.
    func replace(with updated: [CatalogueMirror], why: String) {
        guard updated != mirrors else { return }
        persist(updated, why)
    }

    private func persist(_ updated: [CatalogueMirror], _ what: String) {
        let data: Data
        do {
            data = try JSONEncoder().encode(updated)
        } catch {
            Self.logger.error("mirrors not saved: \(error.localizedDescription, privacy: .public)")
            return
        }
        userDefaults.set(data, forKey: Self.key)
        mirrors = updated
        live.update(updated)
        changes.done("change_setting", what)
    }
}
