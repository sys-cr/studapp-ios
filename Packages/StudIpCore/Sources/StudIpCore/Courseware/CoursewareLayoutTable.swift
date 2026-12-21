//
//  CoursewareLayoutTable.swift
//  StudIpCore / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tables in a `text` block that only arrange a picture next to text.
//
//  Authors often put a picture in one cell and its text in the next. On a
//  phone such a table squeezes the text into a narrow column, and the
//  splitter cannot cut a picture out of a table, so the picture's cell
//  would stay empty. A layout table is therefore rewritten into plain
//  `<div>` blocks before splitting: its cells follow one below the other
//  at full width, and its pictures are cut out in reading order like any
//  other picture.
//
//  A table counts as a layout table when all of these hold:
//  - it contains a picture (directly or in a nested element),
//  - it has no header: no `<th>`, `<thead>` or `<caption>`,
//  - no row has more than `maxColumns` cells.
//  Every other table keeps its table layout; pictures inside it still
//  follow after the block. Tables of text alone are never rewritten:
//  without a header they are often small data tables whose columns
//  belong together, and they leave no empty column behind.
//
//  The rewrite works on the sanitizer's canonical output (see
//  `CoursewareRichText`), where the first `>` after a `<` ends the tag.
//  Rewritten elements lose their attributes; `<col>` and `<colgroup>`
//  are dropped.
//

import Foundation

/// Rewrites layout tables of canonical sanitizer output into plain blocks.
enum CoursewareLayoutTable {
    /// Most cells a row of a layout table may have.
    static let maxColumns = 3

    /// Elements that make up a table's structure.
    private static let structure: Set<String> = [
        "table", "thead", "tbody", "tfoot", "tr", "td", "th", "caption", "colgroup", "col"
    ]

    private enum Token {
        case text(Substring)
        case tag(name: String, isEnd: Bool, raw: Substring)
    }

    private struct Table {
        var hasHeader = false
        var hasImage = false
        var columns = 0
        var cellsInRow = 0

        var isLayout: Bool {
            self.hasImage && self.hasHeader == false && self.columns <= CoursewareLayoutTable.maxColumns
        }

        /// Counts a start tag of the table's own structure.
        mutating func record(_ name: String) {
            switch name {
            case "tr":
                self.cellsInRow = 0
            case "td", "th":
                self.cellsInRow += 1
                self.columns = max(self.columns, self.cellsInRow)
                if name == "th" { self.hasHeader = true }
            case "thead", "caption":
                self.hasHeader = true
            default:
                break
            }
        }
    }

    /// The HTML with every layout table turned into `<div>` blocks.
    static func unwrap(_ html: String) -> String {
        guard html.contains("<table") else { return html }
        let tokens = self.tokenize(html)
        let (tables, owners) = self.measure(tokens)
        guard tables.contains(where: \.isLayout) else { return html }
        var output = ""
        output.reserveCapacity(html.count)
        for (index, token) in tokens.enumerated() {
            switch token {
            case let .text(text):
                output += text
            case let .tag(name, isEnd, raw):
                guard let owner = owners[index], tables[owner].isLayout else {
                    output += raw
                    continue
                }
                if name == "col" || name == "colgroup" { continue }
                output += isEnd ? "</div>" : "<div>"
            }
        }
        return output
    }

    /// Properties of each table, and for every structure tag the table it
    /// belongs to (the innermost open one).
    private static func measure(_ tokens: [Token]) -> (tables: [Table], owners: [Int?]) {
        var tables: [Table] = []
        var open: [Int] = []
        var owners = [Int?](repeating: nil, count: tokens.count)
        for (index, token) in tokens.enumerated() {
            guard case let .tag(name, isEnd, _) = token else { continue }
            if name == "img" {
                open.forEach { tables[$0].hasImage = true }
            } else if name == "table" {
                if isEnd {
                    owners[index] = open.popLast()
                } else {
                    tables.append(Table())
                    open.append(tables.count - 1)
                    owners[index] = tables.count - 1
                }
            } else if self.structure.contains(name), let table = open.last {
                owners[index] = table
                if isEnd == false { tables[table].record(name) }
            }
        }
        return (tables, owners)
    }

    private static func tokenize(_ html: String) -> [Token] {
        var tokens: [Token] = []
        var rest = Substring(html)
        while let open = rest.firstIndex(of: "<"), let close = rest[open...].firstIndex(of: ">") {
            if open > rest.startIndex { tokens.append(.text(rest[..<open])) }
            let raw = rest[open ... close]
            var body = raw.dropFirst()
            let isEnd = body.first == "/"
            if isEnd { body = body.dropFirst() }
            let name = body.prefix { $0.isLetter || $0.isNumber }.lowercased()
            tokens.append(.tag(name: name, isEnd: isEnd, raw: raw))
            rest = rest[rest.index(after: close)...]
        }
        if rest.isEmpty == false { tokens.append(.text(rest)) }
        return tokens
    }
}
