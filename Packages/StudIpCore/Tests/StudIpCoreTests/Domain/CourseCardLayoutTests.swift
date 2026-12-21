//
//  CourseCardLayoutTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The rules of the course page's arrangement: what a course offers, what
//  moving does, and what a stored arrangement means to a build that knows
//  other cards than the one that wrote it.
//

@testable import StudIpCore
import XCTest

final class CourseCardLayoutTests: StudIpTestCase {
    private let catalogue: [CourseCardSlot] = [.description, .schedulePlan, .announcements, .files, .tools]

    // MARK: - Arranged and visible

    func test_onlyTheCardsTheCourseOffersAreArranged() {
        let arranged = CourseCardLayout.appDefault.arranged(in: self.catalogue)

        XCTAssertEqual(arranged, self.catalogue, "a course without lecturers shows no lecturers card")
    }

    func test_aHiddenCardKeepsItsPlaceButLeavesThePage() {
        let layout = CourseCardLayout.appDefault.setting(.announcements, visible: false)

        XCTAssertEqual(layout.arranged(in: self.catalogue), self.catalogue, "the sheet still lists it")
        XCTAssertEqual(
            layout.visible(in: self.catalogue),
            [.description, .schedulePlan, .files, .tools],
            "the page does not"
        )
        XCTAssertFalse(layout.isVisible(.announcements))
    }

    func test_switchingACardBackOnPutsItWhereItWas() {
        let layout = CourseCardLayout.appDefault
            .setting(.announcements, visible: false)
            .setting(.announcements, visible: true)

        XCTAssertEqual(layout.visible(in: self.catalogue), self.catalogue)
    }

    // MARK: - Moving

    func test_movingACardSwapsItWithItsNeighbour() {
        let layout = CourseCardLayout.appDefault.moving(.announcements, by: -1, in: self.catalogue)

        XCTAssertEqual(
            layout.arranged(in: self.catalogue),
            [.description, .announcements, .schedulePlan, .files, .tools]
        )
    }

    func test_movingPastTheEndChangesNothing() {
        let layout = CourseCardLayout.appDefault

        XCTAssertEqual(layout.moving(.description, by: -1, in: self.catalogue), layout)
        XCTAssertEqual(layout.moving(.tools, by: 1, in: self.catalogue), layout)
    }

    func test_movingSkipsTheCardsTheCourseDoesNotOffer() {
        // `announcements` and `files` sit next to each other on this course
        // although the full order has lecturers and participants between
        // them; one move has to swap what the person sees.
        let layout = CourseCardLayout.appDefault.moving(.files, by: -1, in: self.catalogue)

        XCTAssertEqual(
            layout.arranged(in: self.catalogue),
            [.description, .schedulePlan, .files, .announcements, .tools]
        )
    }

    func test_anArrangementKeepsItsSenseOnACourseWithMoreCards() {
        // Arranged on a course without lecturers; the full order must keep
        // the lecturers card where it was.
        let layout = CourseCardLayout.appDefault.moving(.files, by: -1, in: self.catalogue)

        XCTAssertTrue(layout.order.contains(.lecturers))
        XCTAssertEqual(layout.order.count, CourseCardSlot.allCases.count)
    }

    func test_reorderingTakesTheOrderADragLeavesBehind() {
        let dragged: [CourseCardSlot] = [.tools, .description, .schedulePlan, .announcements, .files]

        let layout = CourseCardLayout.appDefault.reordering(to: dragged)

        XCTAssertEqual(layout.arranged(in: self.catalogue), dragged)
    }

    // MARK: - Reading a stored arrangement

    func test_aStoredArrangementIsReadBack() {
        let layout = CourseCardLayout.appDefault
            .setting(.files, visible: false)
            .moving(.tools, by: -1, in: CourseCardSlot.allCases)

        let decoded = CourseCardLayoutCoding.decode(CourseCardLayoutCoding.encode(layout))

        XCTAssertEqual(decoded, layout)
    }

    func test_anUnknownCardIsDropped() {
        let decoded = CourseCardLayoutCoding.decode(["description:1", "crystalBall:1", "files:0"])

        XCTAssertEqual(decoded.order.prefix(2), [.description, .files])
        XCTAssertFalse(decoded.isVisible(.files))
    }

    func test_aCardTheStoredArrangementDoesNotKnowGoesLast() {
        let decoded = CourseCardLayoutCoding.decode(["files:1", "description:1"])

        XCTAssertEqual(decoded.order.prefix(2), [.files, .description])
        XCTAssertEqual(decoded.order.count, CourseCardSlot.allCases.count)
        XCTAssertTrue(decoded.isVisible(.tools), "a card nobody switched off is on")
    }

    func test_aDuplicateEntryIsReadOnce() {
        let decoded = CourseCardLayoutCoding.decode(["files:1", "files:0"])

        XCTAssertEqual(decoded.order.filter { $0 == .files }.count, 1)
        XCTAssertTrue(decoded.isVisible(.files), "the first entry wins")
    }
}
