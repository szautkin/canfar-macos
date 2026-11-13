// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Who made a thing — a run, a fact said of a source: the person, or an
/// assistant. An assistant is the author of what it makes, even when it
/// follows the person's guides (the person, 2026-11-12), and what it made is
/// shown as its own, with the robot. Provenance, never identity: who asked
/// for a run is no part of its cache key.
public enum MadeBy: String, Codable, Sendable, Hashable, CaseIterable {
    case person
    case assistant
}
