// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// `set_spectrum_facts` (plan 59 M4): what the Source pane's menus say of a
/// source — air or vacuum, its spectral unit when guessed, the frame its
/// axis is in, a photometry table's magnitudes — said by an assistant the
/// same way, each one also given back to the file's with "file".
enum SetSpectrumFactsTool {
    static let name = "set_spectrum_facts"

    /// The facts as a tool takes them, one argument each: also what
    /// `open_spectrum` takes.
    struct Facts: Decodable, Sendable, Equatable {
        let medium: String?
        let spectralUnit: String?
        let frame: String?
        let magnitudes: String?

        var changes: [SourceFacts.Name: SourceFacts.Change] {
            var changes: [SourceFacts.Name: SourceFacts.Change] = [:]
            for (name, text) in [(SourceFacts.Name.medium, medium), (.spectralUnit, spectralUnit), (.frame, frame),
                                 (.magnitudes, magnitudes)] {
                guard let text else { continue }
                changes[name] = text.lowercased() == "file" ? .file : .set(text)
            }
            return changes
        }

        var isEmpty: Bool { changes.isEmpty }
    }

    struct Args: Decodable, Sendable {
        let source: String?
        let medium: String?
        let spectralUnit: String?
        let frame: String?
        let magnitudes: String?

        var facts: Facts { Facts(medium: medium, spectralUnit: spectralUnit, frame: frame, magnitudes: magnitudes) }
    }

    /// The facts' schema properties, for this tool and `open_spectrum`.
    static let factsSchema = #"""
    "medium": { "type": "string", "enum": ["air", "vacuum", "file"], "description": "Whether its wavelengths are in air or in vacuum; \"file\" gives back what the file says." },
    "spectralUnit": { "type": "string", "description": "The unit its axis's numbers are in, when the file did not say and Verbinal guessed (an id: a, nm, um, ghz…, or a label): the numbers stay, their unit changes. \"file\" gives back the guess." },
    "frame": { "type": "string", "enum": ["observed", "heliocentric", "barycentric", "file"], "description": "The frame its axis is already in: \"observed\" (not corrected) or a frame — a radial velocity is then not corrected again. \"file\" gives back what the file says." },
    "magnitudes": { "type": "string", "enum": ["AB", "file"], "description": "A photometry table's magnitudes, when its columns do not say: AB. Vega is not taken — its zero points are per band." }
    """#

    /// The arguments that say `facts` of the source `id`.
    static func arguments(source id: UUID, _ facts: SourceFacts) -> [String: JSONValue] {
        var arguments: [String: JSONValue] = ["source": .string(id.uuidString)]
        if let medium = facts.medium { arguments["medium"] = .string(medium.rawValue) }
        if let unit = facts.spectralUnit { arguments["spectralUnit"] = .string(unit) }
        if let frame = facts.frame { arguments["frame"] = .string(frame.rawValue) }
        if let magnitudes = facts.magnitudes { arguments["magnitudes"] = .string(magnitudes.rawValue) }
        return arguments
    }

    static let definition = AIToolDefinition.withStaticSchema(
            name: name,
            description: "Say of a Spec Viewer source what its file does not say, or says otherwise — as the Source pane's menus do: `medium` (air or vacuum), `spectralUnit` (the unit its axis is in, when Verbinal guessed it), `frame` (the frame its axis is already in), `magnitudes` (a photometry table's: AB). Each given back to the file's with \"file\". What you say is yours, the assistant's: shown as an assistant said it, with the robot — never as the person's. It never changes the file, and goes with it into a project (add_to_project `source`), where every run on it is sent it and says it. Answers the view (`sources[].facts`: each fact's value, whose it is — read, taken, said or overridden — and `by`, who said it: person or assistant). Live-applied; no proposal.",
            schema: #"""
            {
              "type": "object",
              "properties": {
                \#(SpecViewerTools.sourceSchema),
                \#(factsSchema)
              },
              "additionalProperties": false
            }
            """#)
}

extension AppState {
    func makeSetSpectrumFactsTool() -> LiveViewTool<SetSpectrumFactsTool.Args, SpecViewSnapshot> {
        makeSetFacts(SetSpectrumFactsTool.definition) { $0.specScreen }
    }

    /// A facts tool of `screen`'s: the Source pane's menus, said by an assistant (plan 69 D3: twins).
    func makeSetFacts(_ definition: AIToolDefinition, _ screen: @escaping @MainActor (AppState) -> WorkspaceScreen)
        -> LiveViewTool<SetSpectrumFactsTool.Args, SpecViewSnapshot> {
        LiveViewTool(definition: definition) { [weak self] args in
            guard let self else { return .failure(.backendError("App state unavailable")) }
            return await MainActor.run {
                let steered = screen(self)
                let model = steered.workspace
                let id: UUID
                if let key = args.source {
                    do throws(ToolFailureReason) {
                        id = try model.source(named: key, of: [.spectrum, .photometry]).id
                    } catch {
                        return .failure(error)
                    }
                } else if let selected = model.selected?.id ?? model.selectedPhotometry?.id {
                    id = selected
                } else {
                    return .failure(.notOpen("No spectrum or photometry is open in \(steered.name)"))
                }
                if args.facts.isEmpty {
                    return .failure(.invalidArgument("Give at least one of medium, spectralUnit, frame or magnitudes"))
                }
                if let problem = self.sayFacts(args.facts, of: id, in: model) { return .failure(problem) }
                let title = model.sources.first { $0.id == id }?.title ?? model.photometry.first { $0.id == id }?.title ?? ""
                self.logSpec(definition.name, "Said of \(title): \(Self.said(args.facts))")
                return .success(self.snapshot(of: steered))
            }
        }
    }

    /// Says `facts` of the source `id`, as the tools give them; why not, when
    /// one is not a value of its fact, or not a fact of its kind.
    func sayFacts(_ facts: SetSpectrumFactsTool.Facts, of id: UUID, in workspace: SpecViewerModel? = nil) -> ToolFailureReason? {
        let model = workspace ?? specViewer
        if model.images.contains(where: { $0.id == id }) { return .invalidArgument("An image does not take spectrum or photometry facts") }
        guard let now = model.facts(of: id) else { return .notOpen("That source is not open there") }
        let isPhotometry = model.photometry.contains { $0.id == id }
        if isPhotometry, facts.medium != nil || facts.spectralUnit != nil || facts.frame != nil {
            return .invalidArgument("A photometry table takes only `magnitudes`")
        }
        // The table's numbers were read as AB on that word: it cannot be taken back from under them.
        if facts.magnitudes?.lowercased() == "file", model.photometry.contains(where: { $0.id == id && $0.table.magnitudes == .said }) {
            return .invalidArgument("The table was read as AB on what was said: close it to take that back")
        }
        if !isPhotometry, facts.magnitudes != nil { return .invalidArgument("`magnitudes` is a photometry table's, not a spectrum's") }
        do {
            // An assistant's word, and its own: shown with the robot, never as the person's (2026-11-12).
            model.setFacts(try now.changing(facts.changes), of: id, by: .assistant)
            return nil
        } catch {
            return .invalidArgument(error.english)
        }
    }

    static func said(_ facts: SetSpectrumFactsTool.Facts) -> String {
        [("medium", facts.medium), ("spectral unit", facts.spectralUnit), ("frame", facts.frame), ("magnitudes", facts.magnitudes)]
            .compactMap { name, value in value.map { "\(name) \($0)" } }.joined(separator: ", ")
    }
}
