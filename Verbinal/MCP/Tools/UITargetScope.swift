// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// An element as the hint tools report it.
struct UITargetView: Encodable, Sendable, Equatable {
    let id: String
    /// A hand tag: the same across runs, languages and redesigns.
    let stable: Bool
    let kind: String
    let name: String?
    var help: String?
    let screen: String
    var area: String?
    /// The list item it belongs to, by name.
    var item: String?
    let enabled: Bool
    /// A folded section or a menu, shut — or a control whose sheet or
    /// popover is not shown: `open_ui` opens it.
    var closed: Bool?
    /// The sheet or popover it opens, by name (plan 30 T2).
    var opens: String?
    /// A menu's item ticked ✓: the one chosen.
    var checked: Bool?
    /// False when it is scrolled out of sight: a hint brings it into view.
    var inSight: Bool?
    /// x, y, width, height in its window's points — where it lies, for one
    /// out of sight.
    let at: [Int]

    init(_ element: UIElement) {
        id = element.id
        stable = element.stable
        kind = element.kind.rawValue
        name = element.name
        help = element.help
        screen = element.screen
        area = element.area
        item = element.item
        enabled = element.enabled
        closed = element.closed ? true : nil
        opens = element.presents
        checked = element.checked ? true : nil
        inSight = element.inSight ? nil : false
        let v = element.inSight ? element.visible : element.frame
        at = [v.minX, v.minY, v.width, v.height].map { Int($0.rounded()) }
    }
}

/// Which elements an assistant names from, and which one a name means — one
/// place for listing, pointing and hinting (plan 27).
enum UITargetScope {
    enum Kind: String, Codable, Sendable {
        /// The controls a person acts on.
        case interactive
        case text
        /// Everything the person can see.
        case all
    }

    /// `window`, as the tools take it.
    enum WindowScope: String, Decodable, Sendable {
        case front, all
    }

    /// The window in front — a sheet over its window, Settings over the
    /// app — or every window.
    static func elements(_ snapshot: UISnapshot, window: WindowScope?) -> [UIElement] {
        guard window != .all, let front = snapshot.front else { return snapshot.elements }
        return snapshot.elements(in: front.index)
    }

    static func filter(_ elements: [UIElement], kind: Kind, screen: String?, contains: String?) -> [UIElement] {
        let prefix = screen?.lowercased()
        let words = contains.map(UIPointerMatcher.normalise).flatMap { $0.isEmpty ? nil : $0 }
        return elements.filter { element in
            let kindFits = switch kind {
            case .interactive: element.kind.isControl
            case .text: element.kind == .text
            case .all: true
            }
            return kindFits
                && prefix.map(element.screen.lowercased().hasPrefix) ?? true
                && words.map { words in
                    // The id and what it says apart, so no match straddles the two.
                    [element.id, target(element).label].contains { UIPointerMatcher.normalise($0).contains(words) }
                } ?? true
        }
    }

    enum Match {
        case found(UIElement)
        /// None, or two equally (`several`): what there is, and the closed
        /// things it may be behind.
        case missing(candidates: [UIElement], closed: [UIElement], several: Bool)
    }

    /// The one element `target` names — by its id, its name, or words of
    /// them — in the window in front, else anywhere on screen; one scrolled
    /// out of sight counts as much as one in sight, and is brought into view.
    /// Two equal matches is a question, not an answer — whichever of them
    /// happens to be showing.
    ///
    /// `preferring`: what the call acts on — sections and menus to open, a
    /// list's entries to select. Those are tried first, so "CFHT" opens the
    /// CFHT collection though rows and texts say CFHT too.
    static func match(_ target: String, in snapshot: UISnapshot, preferring kinds: Set<UIElementKind> = []) -> Match {
        let front = elements(snapshot, window: nil)
        let here = front + (snapshot.front.map { snapshot.outOfSight(in: $0.index) } ?? [])
        lazy var everywhere = snapshot.elements + snapshot.outOfSight
        let hereTargets = targets(here)
        lazy var allTargets = targets(everywhere)
        func best(_ elements: [UIElement], _ targets: [UIPointerMatcher.Target], preferredOnly: Bool) -> UIElement? {
            let among = preferredOnly ? targets.filter { kinds.contains(elements[$0.index].kind) } : targets
            return UIPointerMatcher.best(among, for: target).map { elements[$0.index] }
        }
        if !kinds.isEmpty {
            if let found = best(here, hereTargets, preferredOnly: true) { return .found(found) }
            if let found = best(everywhere, allTargets, preferredOnly: true) { return .found(found) }
        }
        if let found = best(here, hereTargets, preferredOnly: false) { return .found(found) }
        if let found = best(everywhere, allTargets, preferredOnly: false) { return .found(found) }

        // Several is a tie: what tied is offered first, wherever it is.
        var tied = UIPointerMatcher.matches(hereTargets, for: target).map { here[$0.index] }
        if tied.count < 2 { tied = UIPointerMatcher.matches(allTargets, for: target).map { everywhere[$0.index] } }
        let several = tied.count > 1
        // `front` leads `here`, so its targets' indexes are the same.
        let near = UIPointerMatcher.candidates(Array(hereTargets.prefix(front.count)), for: target).map { front[$0.index] }
        var seen: Set<Int> = []
        let candidates = ((several ? tied : []) + near).filter { seen.insert($0.handle).inserted }.prefix(12)
        return .missing(candidates: Array(candidates), closed: Array(front.filter(\.closed).prefix(8)), several: several)
    }

    private static func targets(_ elements: [UIElement]) -> [UIPointerMatcher.Target] {
        elements.enumerated().map { index, element in
            var made = target(element)
            made.index = index
            return made
        }
    }

    /// A control in a list item answers to its words with the item's:
    /// "Relaunch notebook1".
    private static func target(_ element: UIElement) -> UIPointerMatcher.Target {
        let words = [element.name, element.item].compactMap { $0 }.joined(separator: " ")
        return .init(id: element.id, label: words, screen: element.screen, control: element.kind.isControl)
    }
}
