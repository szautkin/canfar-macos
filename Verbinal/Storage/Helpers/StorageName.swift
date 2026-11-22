// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// The names CANFAR storage can take. Asked live (2026-11-09), its service
/// answers a name with a space, "[" or "]" with HTTP 500 ("VOSURI syntax")
/// — even a folder that is there, made through a session's mounted home —
/// one with a letter outside ASCII with 400 ("unmappable characters"), and
/// cuts a path at ";". So Verbinal writes no such name: the storage client
/// refuses one before asking (`problem`), and a name Verbinal makes from a
/// title keeps to what every name there may have (`safe`).
enum StorageName {
    /// What a name Verbinal makes may hold beyond A–Z, a–z and 0–9.
    static let marks: Set<Character> = ["-", "_", ".", "(", ")", "+"]

    /// What storage refuses, or takes for something else, in a name. "#"
    /// is taken for a URI's fragment, sent as %23 or not: "qa79#hash.txt"
    /// was written as "qa79" (QA 79, 79-T-3).
    static let refused: Set<Character> = ["[", "]", "{", "}", "<", ">", "\"", "\\", "^", "`", "|", ";", "?", "%", "#"]

    /// Why storage cannot take `name`; nil when it can.
    static func problem(_ name: String) -> String? {
        let bad = name.unicodeScalars.contains { !$0.isASCII || $0.properties.isWhitespace || $0.value < 0x20 || $0.value == 0x7F }
            || name.contains(where: refused.contains)
        guard bad else { return nil }
        return String(localized: "CANFAR storage cannot take the name “\(name)”: no spaces, no letters with accents, and no [ ] { } < > | ; ? # or marks like them. Letters, digits and - _ . ( ) + are safe.")
    }

    /// `title` as a name storage can take: accents dropped, every other
    /// character outside letters, digits and `marks` made "_", no "_" twice
    /// or at either end, no "." first. "NGC 6720 North" is
    /// "NGC_6720_North"; empty when nothing is left.
    static func safe(_ title: String) -> String {
        let folded = title.applyingTransform(.toLatin, reverse: false)?.applyingTransform(.stripDiacritics, reverse: false) ?? title
        var name = ""
        for character in folded {
            let kept = character.isASCII && (character.isLetter || character.isNumber || marks.contains(character))
            let next: Character = kept ? character : "_"
            if next == "_", name.last == "_" { continue }
            name.append(next)
        }
        while name.first == "." || name.first == "_" { name.removeFirst() }
        while name.last == "_" { name.removeLast() }
        return name
    }
}
