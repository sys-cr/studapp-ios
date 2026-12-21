//
//  CourseCardCatalogueTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Which cards a course page offers: a card without its ground is absent
//  from the page and from the sheet that arranges it.
//

@testable import StudApp
import StudIpCore
import XCTest

final class CourseCardCatalogueTests: XCTestCase {
    private func slots(
        description: Bool = true,
        announcements: Bool = true,
        lecturer: Bool = true,
        files: Bool = true,
        blubber: Bool = true
    ) -> [CourseCardSlot] {
        CourseCardCatalogue.slots(
            hasDescription: description,
            hasAnnouncements: announcements,
            isLecturer: lecturer,
            hasFiles: files,
            hasBlubber: blubber
        )
    }

    func test_aCourseWithEverythingOffersEveryCard() {
        XCTAssertEqual(
            self.slots(),
            [.description, .schedulePlan, .announcements, .lecturers, .participants, .files, .blubber, .tools]
        )
    }

    func test_thePlanAndTheToolsAreAlwaysThere() {
        let bare = self.slots(description: false, announcements: false, lecturer: false, files: false, blubber: false)

        XCTAssertEqual(bare, [.schedulePlan, .lecturers, .tools])
    }

    func test_aCourseWithoutADescriptionOffersNoDescriptionCard() {
        XCTAssertFalse(self.slots(description: false).contains(.description))
    }

    func test_participantsAreForThePeopleTeachingTheCourse() {
        XCTAssertFalse(self.slots(lecturer: false).contains(.participants))
        XCTAssertTrue(self.slots(lecturer: true).contains(.participants))
    }

    func test_aSiteWithoutTheChatOffersNoChatCard() {
        // The page is handed a chat card for every course; only the
        // institution's answer keeps it out of the arrangement.
        XCTAssertFalse(self.slots(blubber: false).contains(.blubber))
    }

    func test_announcementsAndFilesFollowTheInstitution() {
        XCTAssertFalse(self.slots(announcements: false).contains(.announcements))
        XCTAssertFalse(self.slots(files: false).contains(.files))
    }

    func test_theOrderIsTheAppsOwnWhateverTheCourseOffers() {
        let some = self.slots(description: false, lecturer: false)

        XCTAssertEqual(some, [.schedulePlan, .announcements, .lecturers, .files, .blubber, .tools])
    }
}
