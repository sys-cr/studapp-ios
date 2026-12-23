//
//  CoursewareRow.swift
//  StudIpCore / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  What a section shows, row by row. Consecutive `text` blocks are merged
//  into one rich-text row, so a page with many text blocks does not create
//  dozens of web views (one web view per run); a cut-off note or any other
//  block ends the run.
//

import Foundation

/// One row of a section.
public enum CoursewareRow: Hashable, Sendable, Identifiable {
    /// Sanitized HTML of one or more consecutive text blocks, with their pictures.
    case richText(id: String, text: CoursewareRichText)
    /// "Cut – complete in the browser" after an overlong text block.
    case truncated(id: String)
    /// Any other block.
    case block(CoursewareBlock)

    public var id: String {
        switch self {
        case let .richText(id, _), let .truncated(id): id
        case let .block(block): "b-\(block.id)"
        }
    }

    /// The rows for blocks in reading order.
    public static func rows(for blocks: [CoursewareBlock]) -> [CoursewareRow] {
        var builder = Builder()
        for block in blocks {
            guard case let .text(rich) = block.content else {
                builder.flush()
                builder.rows.append(.block(block))
                continue
            }
            builder.add(rich, blockId: block.id)
        }
        builder.flush()
        return builder.rows
    }

    /// Collects rows and the running text.
    private struct Builder {
        var rows: [CoursewareRow] = []
        private var pending: [CoursewareRichText] = []
        private var pendingId = ""

        mutating func add(_ rich: CoursewareRichText, blockId: String) {
            if rich.hasVisibleContent {
                if self.pending.isEmpty { self.pendingId = "t-\(blockId)" }
                self.pending.append(rich)
            }
            if rich.isTruncated {
                self.flush()
                self.rows.append(.truncated(id: "t-\(blockId)-cut"))
            }
        }

        mutating func flush() {
            guard self.pending.isEmpty == false else { return }
            let text = CoursewareRichText.joined(self.pending.map {
                CoursewareRichText(html: $0.html, images: $0.images)
            })
            self.rows.append(.richText(id: self.pendingId, text: text))
            self.pending = []
        }
    }
}
