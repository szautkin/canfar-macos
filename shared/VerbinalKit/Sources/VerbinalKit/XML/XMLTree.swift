// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A small XML document as a tree of elements, by local name — for
/// answers that are documents rather than tables (a DataLink service
/// descriptor). Built with `XMLParser`, so it works on every platform;
/// external entities are never resolved (the answer comes off the network).
public struct XMLTreeElement: Sendable, Equatable {
    public let name: String
    public let attributes: [String: String]
    public private(set) var children: [XMLTreeElement]
    public private(set) var text: String

    /// Deeper than any answer read here nests; beyond it the walks over a
    /// tree (its comparison, its release) could run out of stack.
    static let maxDepth = 256

    public func attribute(_ name: String) -> String? { attributes[name] }

    /// Direct children called `name`.
    public func elements(_ name: String) -> [XMLTreeElement] { children.filter { $0.name == name } }

    /// Every element below this one, depth first.
    public var descendants: [XMLTreeElement] {
        var found: [XMLTreeElement] = []
        var left: [XMLTreeElement] = children.reversed()
        while let next = left.popLast() {
            found.append(next)
            left += next.children.reversed()
        }
        return found
    }

    public enum Failure: LocalizedError, Equatable {
        case notWellFormed(String)

        public var errorDescription: String? {
            switch self {
            case .notWellFormed(let why): why
            }
        }
    }

    public static func parse(_ data: Data) throws(Failure) -> XMLTreeElement {
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        let builder = Builder()
        parser.delegate = builder
        guard parser.parse(), let root = builder.root else {
            if builder.isTooDeep { throw .notWellFormed("elements nested more than \(maxDepth) deep") }
            guard let error = parser.parserError else { throw .notWellFormed("no root element") }
            throw .notWellFormed("\(error.localizedDescription) (line \(parser.lineNumber), column \(parser.columnNumber))")
        }
        return root
    }

    private final class Builder: NSObject, XMLParserDelegate {
        var stack: [XMLTreeElement] = []
        var root: XMLTreeElement?
        var isTooDeep = false

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            guard stack.count < XMLTreeElement.maxDepth else {
                isTooDeep = true
                parser.abortParsing()
                return
            }
            stack.append(XMLTreeElement(name: elementName, attributes: attributeDict, children: [], text: ""))
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard !stack.isEmpty else { return }
            stack[stack.count - 1].text += string
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            guard !stack.isEmpty else { return }
            stack[stack.count - 1].text += String(decoding: CDATABlock, as: UTF8.self)
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?) {
            guard let done = stack.popLast() else { return }
            if stack.isEmpty { root = done } else { stack[stack.count - 1].children.append(done) }
        }
    }
}
