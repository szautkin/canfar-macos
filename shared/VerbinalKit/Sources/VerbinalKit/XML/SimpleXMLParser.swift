// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Lightweight cross-platform XML text extractor, on `XMLParser`: one
/// reading for every platform, that loads nothing from outside the document.
///
/// Names are matched without their namespace prefix. An element's text is all
/// the character data within it, untrimmed, but not the blank runs that only
/// lay a document out. Attributes keep their prefix; namespace declarations
/// are not among them. A document that is not well formed gives nothing.
public enum SimpleXML {

    /// Extracts text content of elements matching a local name (ignoring namespace).
    /// Returns the first match, or nil.
    public static func textOfFirst(localName: String, in xmlString: String) -> String? {
        textsOf(localName: localName, in: xmlString).first
    }

    /// Extracts all elements matching a local name, returning (attributes, textContent) pairs.
    public static func elements(localName: String, in xmlString: String) -> [(attributes: [String: String], text: String)] {
        guard let document = parse(xmlString) else { return [] }
        return document.descendants(named: localName).map { (attributes: $0.attributes, text: $0.text) }
    }

    /// Extracts text content of all elements matching a local name.
    public static func textsOf(localName: String, in xmlString: String) -> [String] {
        elements(localName: localName, in: xmlString).map(\.text)
    }

    /// For each parent matching `parentLocalName`, returns its attributes plus
    /// the descendant elements matching `childLocalName` *scoped to that
    /// parent's subtree*, in document order. This is the difference that
    /// matters for VOSpace listings: `elements(localName: "property", in: xml)`
    /// returns every `<property>` in the document, so per-node parsing has to
    /// scope itself here or every node ends up with the same property values.
    ///
    /// `parentsScopedTo`: when non-nil, only direct children of an element
    /// with this local name count as parents — the same contract as the
    /// Windows client's `nodesElement.Elements(node)`. This matters for
    /// documents whose root element shares the parent's local name — a
    /// VOSpace container GET returns the folder itself as the root
    /// `<vos:node>` with the actual children nested under `<vos:nodes>`;
    /// without scoping, the folder shows up as a child of itself.
    public static func nestedElements(
        parentLocalName: String,
        childLocalName: String,
        in xmlString: String,
        parentsScopedTo wrapperLocalName: String? = nil
    ) -> [(parentAttributes: [String: String], children: [(attributes: [String: String], text: String)])] {
        guard let document = parse(xmlString) else { return [] }
        return document.descendants(named: parentLocalName, childOf: wrapperLocalName).map { parent in
            (parentAttributes: parent.attributes,
             children: parent.descendants(named: childLocalName).map { (attributes: $0.attributes, text: $0.text) })
        }
    }

    /// The document's root element's name and attributes.
    public static func root(in xmlString: String) -> (name: String, attributes: [String: String])? {
        guard case .element(let root)? = parse(xmlString)?.content.first else { return nil }
        return (name: root.name, attributes: root.attributes)
    }

    /// The elements at `path`, each name a direct child of the one before,
    /// from the root's: a descendant's of the same name is not among them.
    public static func elements(path: [String], in xmlString: String) -> [(attributes: [String: String], text: String)] {
        guard let document = parse(xmlString) else { return [] }
        var found = [document]
        for name in path {
            found = found.flatMap { element in
                element.content.compactMap { content -> Element? in
                    guard case .element(let child) = content, child.name == name else { return nil }
                    return child
                }
            }
        }
        return found.map { (attributes: $0.attributes, text: $0.text) }
    }

    /// Each `TABLE` of a VOTable in document order: its `FIELD` names and its
    /// rows' cells, entities decoded.
    public static func tables(in xmlString: String) -> [(fieldNames: [String], rows: [[String]])] {
        guard let document = parse(xmlString) else { return [] }
        return document.descendants(named: "TABLE").map { table in
            (fieldNames: table.descendants(named: "FIELD").map { $0.attributes["name"] ?? "" },
             rows: table.descendants(named: "TR").map { $0.descendants(named: "TD").map(\.text) })
        }
    }

    // MARK: - The tree

    private final class Element {
        enum Content {
            case text(String)
            case element(Element)
        }

        let name: String
        let attributes: [String: String]
        var content: [Content] = []

        init(name: String, attributes: [String: String]) {
            self.name = name
            self.attributes = attributes
        }

        var text: String {
            var text = ""
            var left: [Content] = content.reversed()
            while let next = left.popLast() {
                switch next {
                case .text(let run): text += run
                case .element(let element): left += element.content.reversed()
                }
            }
            return text
        }

        /// Those below this one of this name, in document order; only direct
        /// children of a `wrapper`, when one is given.
        func descendants(named wanted: String, childOf wrapper: String? = nil) -> [Element] {
            var found: [Element] = []
            var left: [(element: Element, holder: String)] = []
            func open(_ element: Element) {
                for case .element(let child) in element.content.reversed() { left.append((child, element.name)) }
            }
            open(self)
            while let (element, holder) = left.popLast() {
                if element.name == wanted && (wrapper == nil || holder == wrapper) { found.append(element) }
                open(element)
            }
            return found
        }
    }

    // MARK: - Reading

    /// The document, as an unnamed element holding its root; nil when it is
    /// not well formed.
    private static func parse(_ xmlString: String) -> Element? {
        let builder = TreeBuilder()
        let parser = XMLParser(data: Data(xmlString.utf8))
        parser.shouldResolveExternalEntities = false
        parser.delegate = builder
        return parser.parse() ? builder.document : nil
    }

    private final class TreeBuilder: NSObject, XMLParserDelegate {
        let document = Element(name: "", attributes: [:])
        private var open: [Element] = []
        /// The character data since the last tag: the parser may hand it over in pieces.
        private var run = ""

        private func endRun() {
            if !run.allSatisfy(\.isWhitespace) { open.last?.content.append(.text(run)) }
            run = ""
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String,
                    namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String]) {
            endRun()
            let element = Element(name: elementName.split(separator: ":").last.map(String.init) ?? elementName,
                                  attributes: attributes.filter { $0.key != "xmlns" && !$0.key.hasPrefix("xmlns:") })
            (open.last ?? document).content.append(.element(element))
            open.append(element)
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            run += string
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            run += String(decoding: CDATABlock, as: UTF8.self)
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String,
                    namespaceURI: String?, qualifiedName: String?) {
            endRun()
            _ = open.popLast()
        }
    }
}
