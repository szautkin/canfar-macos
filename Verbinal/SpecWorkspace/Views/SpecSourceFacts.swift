// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// What a file says, or does not say and was taken, that the person can say
/// otherwise (plan 59 M4, U16): air or vacuum, the axis's unit when it was
/// guessed, the frame the axis is in. Each fact with its value, whose it is,
/// and a menu that says another — or gives the file's back. What is said is
/// kept with the project and sent with every run; `set_spectrum_facts` says
/// the same.
struct SpecSourceFactsSection: View {
    @Environment(\.controlIDPrefix) private var idPrefix
    let source: SpecSource
    let say: (SourceFacts) -> Void

    /// A menu's choice: the file's (or what was taken), or a value said.
    enum Choice: Hashable {
        case file
        case said(String)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let asRead = source.asRead.map { SourceFacts.shown($0, said: SourceFacts()) } ?? []
            ForEach(source.shownFacts, id: \.name) { fact in
                VStack(alignment: .leading, spacing: 3) {
                    Text(Self.title(fact.name)).font(.caption).foregroundStyle(.secondary)
                    picker(fact, file: asRead.first { $0.name == fact.name })
                    if fact.origin != .read {
                        // An assistant's word is its own, with the robot (the person, 2026-11-12).
                        HStack(spacing: 4) {
                            if fact.by == .assistant { Image.agentRobot.accessibilityHidden(true) }
                            Text(Self.whose(fact))
                        }
                        .font(.caption)
                        .foregroundStyle(fact.origin == .taken ? Color.secondary : Color.accentColor)
                        .help(fact.why ?? "")
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func picker(_ fact: SourceFacts.Shown, file: SourceFacts.Shown?) -> some View {
        let chosen: Choice = fact.origin == .said || fact.origin == .overridden ? .said(fact.value) : .file
        var values = Self.values(fact.name, of: source)
        // A tool may say a unit the menu does not list: without its own item the picker is blank.
        if case .said(let said) = chosen, !values.contains(said) { values.append(said) }
        return Picker(Self.title(fact.name), selection: Binding(get: { chosen }, set: { say(Self.facts(source.facts, fact.name, $0)) })) {
            Text(file.map(Self.fileChoice) ?? "").tag(Choice.file)
            Divider()
            ForEach(values, id: \.self) { value in
                Text(Self.value(fact.name, value)).tag(Choice.said(value))
            }
        }
        .labelsHidden()
        .frame(maxWidth: 260, alignment: .leading)
        .pointable("\(idPrefix).source.fact.\(fact.name.rawValue)")
    }

    /// The menu's first item: what the file says, or that it does not.
    static func fileChoice(_ fact: SourceFacts.Shown) -> String {
        if fact.name == .medium, fact.value == Spectrum1D.Medium.unknown.rawValue { return String(localized: "Not said") }
        let value = value(fact.name, fact.value)
        return fact.origin == .read ? String(localized: "\(value) (from the file)") : String(localized: "\(value) (taken)")
    }

    // MARK: - Words and values

    static func title(_ name: SourceFacts.Name) -> String {
        switch name {
        case .medium: String(localized: "Wavelengths")
        case .spectralUnit: String(localized: "Axis unit")
        case .frame: String(localized: "Frame")
        case .magnitudes: String(localized: "Magnitudes")
        }
    }

    /// Whose a fact is, as the person reads it.
    static func whose(_ fact: SourceFacts.Shown) -> String {
        switch fact.origin {
        case .read: String(localized: "From the file")
        case .taken: String(localized: "Taken, as the file does not say")
        case .said: fact.by == .assistant ? String(localized: "An assistant said") : String(localized: "You said")
        case .overridden: fact.by == .assistant ? String(localized: "An assistant said; the file says otherwise")
            : String(localized: "You said; the file says otherwise")
        }
    }

    /// A fact's value as the person reads it.
    static func value(_ name: SourceFacts.Name, _ value: String) -> String {
        switch name {
        case .medium: Spectrum1D.Medium(rawValue: value)?.said ?? value
        case .spectralUnit: SpectralUnit.unit(withID: value)?.label ?? value
        case .frame: SourceFacts.Frame(rawValue: value)?.said ?? value
        case .magnitudes: value
        }
    }

    /// What can be said of a fact: air or vacuum; a unit of the axis's kind;
    /// a frame.
    static func values(_ name: SourceFacts.Name, of source: SpecSource) -> [String] {
        switch name {
        case .medium: [Spectrum1D.Medium.air.rawValue, Spectrum1D.Medium.vacuum.rawValue]
        case .spectralUnit:
            SpectralUnit.all.filter { $0.dimension == source.asRead?.spectralUnit.dimension }.map(\.id)
        case .frame: SourceFacts.Frame.allCases.map(\.rawValue)
        case .magnitudes: SourceFacts.MagnitudeSystem.allCases.map(\.rawValue)
        }
    }

    /// `facts` with `name` said as `choice`: the file's back, or a value.
    static func facts(_ facts: SourceFacts, _ name: SourceFacts.Name, _ choice: Choice) -> SourceFacts {
        let change: SourceFacts.Change
        switch choice {
        case .file: change = .file
        case .said(let value): change = .set(value)
        }
        return (try? facts.changing([name: change])) ?? facts
    }
}
