//
//  CourseCardLayout.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Which cards a course page shows, and in which order.
//
//  The page has a fixed head – the course's name, its colour and the next
//  session – and below it a stack of cards. Everything in that stack can
//  be moved and switched off, per course or for all of them, which is the
//  whole of this type: the order, the hidden ones, and the rules for
//  reading a stored arrangement back.
//
//  A card the course cannot fill is not part of the arrangement at all: a
//  course without a description, a site without announcements, a person
//  who is not teaching the course. Such a card is missing from the page
//  and from the sheet, rather than sitting there switched off, which is
//  why the catalogue is passed in rather than taken from `allCases`.
//

import Foundation

/// One card of the course page.
///
/// The raw values are persisted, so renaming a case needs a migration;
/// an unknown one is dropped when the arrangement is read.
public enum CourseCardSlot: String, CaseIterable, Codable, Hashable, Sendable {
    /// The course's description text.
    case description
    /// The sessions after the next one.
    case schedulePlan
    /// The course's announcements.
    case announcements
    /// Who teaches the course.
    case lecturers
    /// Who takes part – only for the people teaching it.
    case participants
    /// The course's files.
    case files
    /// The course's chat.
    case blubber
    /// The course's tools in Stud.IP: forum, wiki, Courseware.
    case tools
}

/// An arrangement of the course page: the order of its cards and the ones
/// switched off.
public struct CourseCardLayout: Equatable, Sendable {
    /// Every known card, in the order the page shows them.
    public let order: [CourseCardSlot]

    /// The cards the person switched off. They keep their place in the
    /// order, so switching one back on puts it where it was.
    public let hidden: Set<CourseCardSlot>

    /// The app's own arrangement: the catalogue's order, nothing hidden.
    public static let appDefault = CourseCardLayout(
        order: CourseCardSlot.allCases,
        hidden: []
    )

    /// Creates an arrangement.
    public init(order: [CourseCardSlot], hidden: Set<CourseCardSlot>) {
        self.order = order
        self.hidden = hidden
    }

    /// The cards this course can fill, in the arranged order – what the
    /// sheet lists.
    public func arranged(in catalogue: [CourseCardSlot]) -> [CourseCardSlot] {
        let offered = Set(catalogue)
        let known = self.order.filter { offered.contains($0) }
        // A card the app learned after this arrangement was stored goes
        // last, where it cannot push the person's own order around.
        let added = catalogue.filter { self.order.contains($0) == false }
        return known + added
    }

    /// The cards the page actually renders: arranged, minus the ones
    /// switched off.
    public func visible(in catalogue: [CourseCardSlot]) -> [CourseCardSlot] {
        self.arranged(in: catalogue).filter { self.hidden.contains($0) == false }
    }

    /// Whether the card is switched on.
    public func isVisible(_ slot: CourseCardSlot) -> Bool {
        self.hidden.contains(slot) == false
    }

    /// The same arrangement with `slot` switched on or off.
    public func setting(_ slot: CourseCardSlot, visible: Bool) -> CourseCardLayout {
        var hidden = self.hidden
        if visible {
            hidden.remove(slot)
        } else {
            hidden.insert(slot)
        }
        return CourseCardLayout(order: self.order, hidden: hidden)
    }

    /// The same arrangement with `slot` moved one place up or down among
    /// the cards of `catalogue`; unchanged at either end.
    ///
    /// Moving happens inside what the course offers, but is written back
    /// into the full order, so an arrangement made on one course keeps
    /// its sense on another that offers more cards.
    public func moving(
        _ slot: CourseCardSlot,
        by offset: Int,
        in catalogue: [CourseCardSlot]
    ) -> CourseCardLayout {
        var arranged = self.arranged(in: catalogue)
        guard let from = arranged.firstIndex(of: slot) else { return self }
        let to = from + offset
        guard arranged.indices.contains(to) else { return self }
        arranged.swapAt(from, to)
        return CourseCardLayout(order: self.merging(arranged), hidden: self.hidden)
    }

    /// The same arrangement with the cards of `catalogue` in the given
    /// order, as a drag leaves them.
    public func reordering(to arranged: [CourseCardSlot]) -> CourseCardLayout {
        CourseCardLayout(order: self.merging(arranged), hidden: self.hidden)
    }

    /// Writes `arranged` back into the full order: the cards it names take
    /// their new places, every other card keeps the place it had.
    private func merging(_ arranged: [CourseCardSlot]) -> [CourseCardSlot] {
        let touched = Set(arranged)
        var remaining = arranged[...]
        var merged: [CourseCardSlot] = []
        for slot in self.order {
            if touched.contains(slot) {
                if let next = remaining.first {
                    merged.append(next)
                    remaining = remaining.dropFirst()
                }
            } else {
                merged.append(slot)
            }
        }
        merged.append(contentsOf: remaining)
        return merged
    }
}

/// Reading and writing an arrangement as a list of strings, the form the
/// stores keep it in (`"files:0"` – card, switched off).
public enum CourseCardLayoutCoding {
    /// One entry per card, in order; `1` for shown, `0` for hidden.
    public static func encode(_ layout: CourseCardLayout) -> [String] {
        layout.order.map { "\($0.rawValue):\(layout.isVisible($0) ? 1 : 0)" }
    }

    /// The arrangement a stored list describes.
    ///
    /// Cards this build does not know are dropped, cards it knows but the
    /// list does not name are appended in catalogue order: an app that
    /// gained a card shows it, and one that lost it does not trip over
    /// the leftover.
    public static func decode(_ raw: [String]) -> CourseCardLayout {
        var order: [CourseCardSlot] = []
        var hidden: Set<CourseCardSlot> = []
        for entry in raw {
            let parts = entry.split(separator: ":", maxSplits: 1)
            guard let name = parts.first,
                  let slot = CourseCardSlot(rawValue: String(name)),
                  order.contains(slot) == false
            else { continue }
            order.append(slot)
            if parts.count == 2, parts[1] == "0" {
                hidden.insert(slot)
            }
        }
        let missing = CourseCardSlot.allCases.filter { order.contains($0) == false }
        return CourseCardLayout(order: order + missing, hidden: hidden)
    }
}
