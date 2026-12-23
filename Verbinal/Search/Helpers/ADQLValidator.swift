// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// One thing wrong with a query, and where.
struct ADQLProblem: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        /// `LIMIT n`; ADQL writes `SELECT TOP n`.
        case limit
        case unknownTable(String)
        case unknownColumn(table: String, column: String)
        /// A column written bare that none of the tables joined has.
        case unknownBareColumn(column: String)
        /// `reference` names `column`, which every table in `tables` has.
        case ambiguous(reference: String, column: String, tables: [String])
        /// Something after `;`: a query is one SELECT (plan 74 S-B6: `; DROP TABLE x`
        /// was read as a column "DROP").
        case secondStatement
        /// A circle's radius CADC refuses: at most 0, or above 90 degrees (plan 74 S-B3).
        case circleRadius(String)
    }

    /// Character offsets of the offending text.
    let range: Range<Int>
    let kind: Kind
    /// What to write instead, when there is one obvious answer.
    let fix: String?

    /// English, for agents (and tests).
    var message: String {
        switch kind {
        case .limit: return "ADQL has no LIMIT"
        case .unknownTable(let t): return "no table \"\(t)\" in this service"
        case .unknownColumn(let t, let c): return "\(t) has no column \"\(c)\""
        case .unknownBareColumn(let c): return "no table here has a column \"\(c)\""
        case .ambiguous(let r, let c, let ts): return "\(r) is ambiguous — \(c) is in \(ts.joined(separator: " and "))"
        case .secondStatement: return "a second statement after \";\" — a query is one SELECT"
        case .circleRadius(let r): return "a circle's radius is above 0 and at most 90 degrees, not \(r)"
        }
    }

    /// The words in an agent's refusal: the message and its fix.
    var summary: String { fix.map { "\(message) — write \($0)" } ?? message }

    /// The same, in the person's language, for the editor's list.
    var localizedSummary: String {
        let text: String
        switch kind {
        case .limit: text = String(localized: "ADQL has no LIMIT")
        case .unknownTable(let t): text = String(localized: "no table \"\(t)\" in this service")
        case .unknownColumn(let t, let c): text = String(localized: "\(t) has no column \"\(c)\"")
        case .unknownBareColumn(let c): text = String(localized: "no table here has a column \"\(c)\"")
        case .ambiguous(let r, let c, let ts):
            text = String(localized: "\(r) is ambiguous — \(c) is in \(ts.joined(separator: ", "))")
        case .secondStatement: text = String(localized: "a second statement after “;” — a query is one SELECT")
        case .circleRadius(let r): text = String(localized: "a circle's radius is above 0 and at most 90 degrees, not \(r)")
        }
        return fix.map { String(localized: "\(text) — write \($0)") } ?? text
    }

    func text(in adql: String) -> String {
        let characters = Array(adql)
        let upper = min(range.upperBound, characters.count)
        guard range.lowerBound < upper else { return "" }
        return String(characters[range.lowerBound..<upper])
    }
}

/// Catches the ADQL mistakes CADC would reject, before the round trip.
///
/// Not a parser, deliberately: a parser that is 95 % right refuses good
/// queries, and a false positive here disables Execute on a query that
/// would have worked. It reads what FROM/JOIN name and every
/// `qualifier.column`, and reports only what it is sure of — anything it
/// cannot resolve (a subquery, a function, a table not in the schema's
/// view) is left alone. String literals, quoted names and comments are
/// blanked first, so `'o.obsID'` in a literal, or `"Cal. Lev."` as a name,
/// is never read as a column.
///
/// Rules: `LIMIT` (ADQL writes `SELECT TOP n`); a table the service does
/// not have; a column a table does not have, written with its table or
/// bare; and a column two joined tables share, written bare (`obsID`) or
/// with a bare table name (`Plane.obsID`) — CADC answers "Column [obsID]
/// is ambiguous" (`caom2.Plane.obsID` or an alias is fine).
enum ADQLValidator {

    /// Everything this is sure is wrong, in order. Empty means "nothing
    /// this can be sure about", not "valid". Without a schema only the
    /// dialect rules apply.
    static func problems(in adql: String, schema: TapSchema?) -> [ADQLProblem] {
        var tokens = tokenize(masked(adql))
        var problems: [ADQLProblem] = []
        // One statement: what follows `;` is refused as itself, and not read as this query's
        // columns ("caom2.Plane has no column "DROP"", plan 74 S-B6). A `;` that ends it is left.
        if let end = tokens.firstIndex(where: { $0.text == ";" }) {
            if let next = tokens[(end + 1)...].first(where: { $0.text != ";" }), let last = tokens.last {
                problems.append(ADQLProblem(range: next.range.lowerBound..<last.range.upperBound, kind: .secondStatement, fix: nil))
            }
            tokens = Array(tokens[..<end])
        }
        problems += dialectProblems(tokens) + radiusProblems(tokens)
        guard let schema, !schema.isEmpty else { return problems.sorted { $0.range.lowerBound < $1.range.lowerBound } }

        let from = fromEntries(tokens)
        let unknownTables = from.compactMap { entry -> ADQLProblem? in
            guard schema.table(entry.written) == nil else { return nil }
            return ADQLProblem(range: entry.range, kind: .unknownTable(entry.written),
                               fix: nearest(entry.written, in: schema.tables.map(\.name)))
        }
        // Columns of a table that does not exist are noise.
        guard unknownTables.isEmpty else { return (problems + unknownTables).sorted { $0.range.lowerBound < $1.range.lowerBound } }

        for reference in tokens where reference.parts.count >= 2 && !from.contains(where: { $0.range == reference.range }) {
            let qualifier = reference.parts.dropLast().joined(separator: ".")
            let column = reference.parts.last!
            let table: String
            if let aliased = from.first(where: { $0.alias.map { same($0, qualifier) } ?? false }) {
                table = aliased.written
            } else if let full = from.first(where: { same($0.written, qualifier) }) {
                table = full.written
            } else if case let named = from.filter({ same($0.bare, qualifier) }), !named.isEmpty {
                let owners = from.filter { schema.table($0.written)?.column(column) != nil }.map(\.written)
                if owners.count > 1 {
                    problems.append(ADQLProblem(
                        range: reference.range,
                        kind: .ambiguous(reference: "\(qualifier).\(column)", column: column, tables: owners),
                        fix: "\(named[0].written).\(column)"))
                    continue
                }
                // Two schemas' tables of one bare name: the one that has the column.
                table = (named.first { schema.table($0.written)?.column(column) != nil } ?? named[0]).written
            } else {
                continue   // not an alias or a table here: a function, a subquery, or unknowable
            }
            guard let resolved = schema.table(table), resolved.column(column) == nil else { continue }
            problems.append(ADQLProblem(
                range: reference.range, kind: .unknownColumn(table: table, column: column),
                fix: nearest(column, in: resolved.columns.map(\.name)).map { "\(qualifier).\($0)" }))
        }
        problems += bareColumnProblems(tokens, from: from, schema: schema)
        return problems.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// Words never written as a column: ADQL's own, the types CAST names, and
    /// the frames geometry names.
    private static let notColumns: Set<String> = keywords.union([
        "double", "precision", "real", "integer", "int", "smallint", "bigint", "char", "character", "varchar",
        "varying", "timestamp", "date", "time", "boolean", "nulls", "first", "last", "escape", "any", "some",
        "icrs", "galactic", "fk4", "fk5", "ecliptic",
    ])

    /// Words ADQL keeps for itself — never a column.
    private static let keywords: Set<String> = clauseWords.union([
        "from", "distinct", "all", "by", "asc", "desc", "not", "in", "between", "like", "ilike", "is", "null",
        "true", "false", "case", "when", "then", "else", "end", "exists", "intersect", "except",
    ])

    /// A column written bare that no table here has (QA 2026-10-15, 4.7),
    /// or that more than one joined table has (QA M16: `obsID` in a
    /// Plane–Observation join passed). The check refuses the query, so only
    /// where it can be sure: one SELECT (a subquery's FROM would be mixed
    /// in), and a word that is not a table, an alias, a name the query gives
    /// (`AS r`, or `ra r` without AS), a function, a qualifier (`Plane.*`),
    /// a USING column, a keyword or a type. A column no table has, only when
    /// every table's columns are known.
    private static func bareColumnProblems(_ tokens: [Token], from: [FromEntry], schema: TapSchema) -> [ADQLProblem] {
        guard !from.isEmpty, tokens.filter({ same($0.text, "select") }).count == 1 else { return [] }
        let resolved = from.compactMap { schema.table($0.written) }
        let columnsKnown = resolved.count == from.count && resolved.allSatisfy { !$0.columns.isEmpty }
        let tables = Set(from.map(\.range.lowerBound))
        let names = Set(from.flatMap { [$0.written, $0.bare] + [$0.alias].compactMap { $0 } }.map { $0.lowercased() })
        let given = givenNames(tokens)
        let arguments = argumentFroms(tokens)
        var problems: [ADQLProblem] = []
        var usingDepth = 0, inUsing = false
        for (i, token) in tokens.enumerated() {
            if inUsing {
                if token.text == "(" { usingDepth += 1 }
                if token.text == ")" { usingDepth -= 1; if usingDepth <= 0 { inUsing = false } }
                continue
            }
            if same(token.text, "using") { inUsing = true; usingDepth = 0; continue }
            let word = token.text.lowercased()
            guard token.isIdentifier, token.parts.count == 1, !tables.contains(token.range.lowerBound),
                  !notColumns.contains(word), !names.contains(word), !given.contains(word),
                  // `EXTRACT(YEAR FROM …)`'s YEAR; `"p".ra`, whose qualifier is quoted.
                  !arguments.contains(i + 1), !(i > 0 && tokens[i - 1].text == "."),
                  !(i + 1 < tokens.count && ["(", "."].contains(tokens[i + 1].text)) else { continue }
            let owners = from.filter { schema.table($0.written)?.column(token.text) != nil }.map(\.written)
            if owners.count > 1 {
                problems.append(ADQLProblem(range: token.range,
                                            kind: .ambiguous(reference: token.text, column: token.text, tables: owners),
                                            fix: nil))
            } else if owners.isEmpty, columnsKnown {
                let kind: ADQLProblem.Kind = from.count == 1
                    ? .unknownColumn(table: from[0].written, column: token.text)
                    : .unknownBareColumn(column: token.text)
                problems.append(ADQLProblem(range: token.range, kind: kind,
                                            fix: nearest(token.text, in: resolved.flatMap { $0.columns.map(\.name) })))
            }
        }
        return problems
    }

    /// The names a query gives what it selects: after AS, and after an
    /// expression without it (`SELECT ra r`, `COUNT(*) n`, `'x' label`) —
    /// a number counts, but not TOP's. Never a table's column.
    private static func givenNames(_ tokens: [Token]) -> Set<String> {
        var given = Set<String>()
        for i in tokens.indices.dropFirst() where tokens[i].isIdentifier && tokens[i].parts.count == 1 {
            let before = tokens[i - 1]
            let afterExpression = [")", "'"].contains(before.text)
                || (before.isIdentifier && !notColumns.contains(before.text.lowercased()))
                || (before.text.first?.isNumber == true && !(i >= 2 && same(tokens[i - 2].text, "top")))
            if same(before.text, "as") || afterExpression { given.insert(tokens[i].text.lowercased()) }
        }
        return given
    }

    // MARK: - Rules

    /// `LIMIT n` — ADQL writes `SELECT TOP n` (CADC rejects LIMIT).
    private static func dialectProblems(_ tokens: [Token]) -> [ADQLProblem] {
        tokens.indices.compactMap { i in
            guard same(tokens[i].text, "limit"), i + 1 < tokens.count, Int(tokens[i + 1].text) != nil else { return nil }
            return ADQLProblem(range: tokens[i].range.lowerBound..<tokens[i + 1].range.upperBound,
                               kind: .limit, fix: "SELECT TOP \(tokens[i + 1].text)")
        }
    }

    /// A `CIRCLE(…)` whose radius — its last argument, a number written out —
    /// CADC refuses: at most 0, or above 90 degrees. CADC answered that as
    /// HTTP 500, a failure of its own, and was asked again three times (plan
    /// 74 S-B3). A radius that is an expression or a column is left alone.
    private static func radiusProblems(_ tokens: [Token]) -> [ADQLProblem] {
        var problems: [ADQLProblem] = []
        for i in tokens.indices where same(tokens[i].text, "circle") && i + 1 < tokens.count && tokens[i + 1].text == "(" {
            var arguments: [[Token]] = [[]]
            var depth = 1
            var j = i + 2
            while j < tokens.count, depth > 0 {
                switch tokens[j].text {
                case "(": depth += 1; arguments[arguments.count - 1].append(tokens[j])
                case ")": depth -= 1; if depth > 0 { arguments[arguments.count - 1].append(tokens[j]) }
                case "," where depth == 1: arguments.append([])
                default: arguments[arguments.count - 1].append(tokens[j])
                }
                j += 1
            }
            // CIRCLE('ICRS', ra, dec, r) or CIRCLE(ra, dec, r); the frame's literal is blanked.
            guard depth == 0, arguments.count >= 3, let radius = arguments.last, let first = radius.first, let last = radius.last
            else { continue }
            let written = radius.map(\.text).joined()
            guard let value = Double(written), !ADQL.isSearchRadius(value) else { continue }
            problems.append(ADQLProblem(range: first.range.lowerBound..<last.range.upperBound, kind: .circleRadius(written), fix: nil))
        }
        return problems
    }

    /// The rows a query asks for: the `TOP n` of its own SELECT, not a
    /// subquery's; nil without one.
    static func top(_ adql: String) -> Int? {
        let tokens = tokenize(masked(adql))
        var depth = 0
        for (i, token) in tokens.enumerated() {
            if token.text == "(" { depth += 1 }
            if token.text == ")" { depth -= 1 }
            guard depth == 0, same(token.text, "select") else { continue }
            var at = i + 1
            if at < tokens.count, same(tokens[at].text, "all") || same(tokens[at].text, "distinct") { at += 1 }
            guard at + 1 < tokens.count, same(tokens[at].text, "top") else { return nil }
            return Int(tokens[at + 1].text)
        }
        return nil
    }

    /// The closest known name, when exactly one is close: another case, a
    /// prefix, or the schema-qualified form of a bare name. Not an edit
    /// distance — a wrong "did you mean" is worse than none.
    private static func nearest(_ given: String, in known: [String]) -> String? {
        let lower = given.lowercased()
        let hits = Set(known.filter { name in
            let candidate = name.lowercased()
            let bare = candidate.split(separator: ".").last.map(String.init) ?? candidate
            return candidate == lower || candidate.hasPrefix(lower) || lower.hasPrefix(candidate) || bare == lower
        })
        return hits.count == 1 ? hits.first : nil
    }

    // MARK: - Reading the text

    // Internal, not private: `ADQLIdentifier` reads queries the same way.

    struct Token {
        let text: String
        let range: Range<Int>
        /// A dotted identifier's parts; one part for a plain word.
        var parts: [String] { text.split(separator: ".", omittingEmptySubsequences: false).map(String.init) }
        var isIdentifier: Bool { text.first.map { $0.isLetter || $0 == "_" } ?? false }
    }

    struct FromEntry {
        let written: String
        let range: Range<Int>
        let alias: String?
        var bare: String { written.split(separator: ".").last.map(String.init) ?? written }
    }

    private static let clauseWords: Set<String> = [
        "where", "on", "group", "order", "having", "limit", "using", "select", "join", "inner", "left",
        "right", "outer", "full", "cross", "natural", "union", "as", "top", "offset", "and", "or",
    ]

    /// The FROMs that are a function's own word, `EXTRACT(YEAR FROM …)`, and
    /// name no table: those inside parentheses that hold no query.
    private static func argumentFroms(_ tokens: [Token]) -> Set<Int> {
        var found = Set<Int>()
        var queries: [Bool] = []
        for (i, token) in tokens.enumerated() {
            if token.text == "(" {
                queries.append(i + 1 < tokens.count && (same(tokens[i + 1].text, "select") || tokens[i + 1].text == "("))
            } else if token.text == ")" {
                _ = queries.popLast()
            } else if same(token.text, "from"), queries.last == false {
                found.insert(i)
            }
        }
        return found
    }

    /// Tables after FROM (and its commas) and each JOIN, with their aliases.
    static func fromEntries(_ tokens: [Token]) -> [FromEntry] {
        var entries: [FromEntry] = []
        let arguments = argumentFroms(tokens)
        var i = 0
        while i < tokens.count {
            let word = tokens[i].text.lowercased()
            guard word == "from" && !arguments.contains(i) || word == "join" else { i += 1; continue }
            repeat {
                i += 1
                guard i < tokens.count, tokens[i].isIdentifier, !clauseWords.contains(tokens[i].text.lowercased()) else { break }
                let table = tokens[i]
                var alias: String?
                if i + 1 < tokens.count, same(tokens[i + 1].text, "as"), i + 2 < tokens.count {
                    alias = tokens[i + 2].text
                    i += 2
                } else if i + 1 < tokens.count, tokens[i + 1].isIdentifier || tokens[i + 1].text == "\"",
                          !clauseWords.contains(tokens[i + 1].text.lowercased()) {
                    alias = tokens[i + 1].text
                    i += 1
                }
                // A quoted alias is two quote marks here; past the second, or the tables after it are lost.
                if alias == "\"", i + 1 < tokens.count, tokens[i + 1].text == "\"" { i += 1 }
                entries.append(FromEntry(written: table.text, range: table.range, alias: alias))
                i += 1
            } while word == "from" && i < tokens.count && tokens[i].text == ","
        }
        return entries
    }

    /// Dotted identifiers and numbers as tokens; every other non-space
    /// character is a token of its own.
    static func tokenize(_ characters: [Character]) -> [Token] {
        var tokens: [Token] = []
        var i = 0
        func isWord(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }
        while i < characters.count {
            let c = characters[i]
            if c.isWhitespace { i += 1; continue }
            let start = i
            if isWord(c) {
                while i < characters.count,
                      isWord(characters[i]) || (characters[i] == "." && i + 1 < characters.count && isWord(characters[i + 1])
                                                 && (characters[start].isLetter || characters[start] == "_")) {
                    i += 1
                }
            } else {
                i += 1
            }
            tokens.append(Token(text: String(characters[start..<i]), range: start..<i))
        }
        return tokens
    }

    /// The query with string literals, quoted names (`"Cal. Lev."`) and
    /// comments blanked, offsets kept. A quoted name is left alone: what is
    /// in it need not be a word.
    static func masked(_ adql: String) -> [Character] {
        var characters = Array(adql)
        var i = 0
        while i < characters.count {
            if characters[i] == "'" || characters[i] == "\"" {
                let quote = characters[i]
                i += 1
                while i < characters.count {
                    if characters[i] == quote {
                        if i + 1 < characters.count, characters[i + 1] == quote { characters[i] = " "; characters[i + 1] = " "; i += 2; continue }
                        break
                    }
                    characters[i] = " "
                    i += 1
                }
                i += 1
            } else if characters[i] == "-", i + 1 < characters.count, characters[i + 1] == "-" {
                while i < characters.count, characters[i] != "\n" { characters[i] = " "; i += 1 }
            } else if characters[i] == "/", i + 1 < characters.count, characters[i + 1] == "*" {
                // Past the opening first: `/*/` does not close what it opens.
                characters[i] = " "
                characters[i + 1] = " "
                i += 2
                while i < characters.count, !(characters[i] == "*" && i + 1 < characters.count && characters[i + 1] == "/") {
                    characters[i] = " "
                    i += 1
                }
                if i < characters.count { characters[i] = " " }
                if i + 1 < characters.count { characters[i + 1] = " " }
                i += 2
            } else {
                i += 1
            }
        }
        return characters
    }

    static func same(_ a: String, _ b: String) -> Bool {
        a.caseInsensitiveCompare(b) == .orderedSame
    }
}
