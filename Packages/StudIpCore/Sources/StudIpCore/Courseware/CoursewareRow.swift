//
//  CoursewareRow.swift
//  StudIpCore / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  What a section shows, row by row. Text pieces of consecutive `text`
//  blocks are merged into one HTML row, so a page with many text blocks
//  does not create dozens of web views (one web view per run); a picture,
//  a cut-off note or any other block ends the run.
//

import Foundation

/// One row of a section.
public enum CoursewareRow: Hashable, Sendable, Identifiable {
    /// Sanitized HTML of one or more consecutive text pieces.
    case html(id: String, html: String)
    /// A picture from Stud.IP's file store.
    case image(id: String, image: CoursewareImage)
    /// A picture from elsewhere, offered as a link only.
    case externalImage(id: String, url: URL?, alt: String)
    /// "Cut – complete in the browser" after an overlong text block.
    case truncated(id: String)
    /// Any other block.
    case block(CoursewareBlock)

    public var id: String {
        switch self {
        case let .html(id, _), let .image(id, _), let .externalImage(id, _, _), let .truncated(id): id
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

    /// Collects rows and the running HTML piece.
    private struct Builder {
        var rows: [CoursewareRow] = []
        private var pending: [String] = []
        private var pendingId = ""

        mutating func add(_ rich: CoursewareRichText, blockId: String) {
            for (index, segment) in rich.segments.enumerated() {
                let id = "t-\(blockId)-\(index)"
                switch segment {
                case let .html(html):
                    if self.pending.isEmpty { self.pendingId = id }
                    self.pending.append(html)
                case let .image(image):
                    self.flush()
                    self.rows.append(.image(id: id, image: image))
                case let .externalImage(url, alt):
                    self.flush()
                    self.rows.append(.externalImage(id: id, url: url, alt: alt))
                }
            }
            if rich.isTruncated {
                self.flush()
                self.rows.append(.truncated(id: "t-\(blockId)-cut"))
            }
        }

        mutating func flush() {
            guard self.pending.isEmpty == false else { return }
            self.rows.append(.html(id: self.pendingId, html: self.pending.joined(separator: "\n")))
            self.pending = []
        }
    }
}
