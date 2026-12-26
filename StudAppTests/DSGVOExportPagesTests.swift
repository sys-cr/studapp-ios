//
//  DSGVOExportPagesTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The export's pages have to show what the device keeps: the courses it
//  is waiting on, and every switch the person has set. What is left out
//  is named on the cover instead.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class DSGVOExportPagesTests: XCTestCase {
    private let moment = Date(timeIntervalSince1970: 1_800_000_000)

    private func pages(
        enrolments: [PendingEnrolment] = [],
        settings: ExportedAppSettings = ExportedAppSettings(matomoOptIn: false)
    ) -> [DSGVOPDFPage] {
        buildPages(from: ExportBundle(
            version: DSGVODataExporter.formatVersion,
            exportedAt: self.moment,
            orgId: "demo",
            userProfile: nil,
            courseMemberships: [],
            messages: [],
            openedFiles: [],
            pendingEnrolments: enrolments,
            appSettings: settings
        ))
    }

    private func cover(_ pages: [DSGVOPDFPage]) throws -> DSGVOPDFCover {
        try XCTUnwrap(pages.lazy.compactMap { page in
            if case let .cover(cover) = page { return cover }
            return nil
        }.first)
    }

    private func cards(_ pages: [DSGVOPDFPage]) -> [DSGVOPDFCard] {
        pages.flatMap { page -> [DSGVOPDFCard] in
            guard case let .content(blocks) = page else { return [] }
            return blocks.compactMap { block in
                if case let .card(card) = block { return card }
                return nil
            }
        }
    }

    func test_pages_showWhatWasWrittenButNotSent() {
        let item = BlubberOutboxItem(
            id: "o1", orgId: "demo", threadId: "t1", authorId: "me", content: "Wartet noch",
            createdAt: self.moment, attempt: 0, state: .sending
        )
        let bundle = ExportBundle(
            version: DSGVODataExporter.formatVersion, exportedAt: self.moment, orgId: "demo",
            userProfile: nil, courseMemberships: [], messages: [], openedFiles: [],
            unsentMessages: [ExportedUnsentMessage(item)],
            unfinishedChat: ExportedUnfinishedChat(BlubberPrivateChatDraft(
                participants: [.stub("u1")], message: "Hallo"
            )),
            appSettings: ExportedAppSettings(matomoOptIn: false)
        )

        let texts = self.cards(buildPages(from: bundle)).flatMap(\.rows).map(\.value)

        XCTAssertTrue(texts.contains("Wartet noch"))
        XCTAssertTrue(texts.contains("Hallo"))
    }

    func test_pages_showTheDatesThePersonMade() throws {
        let slot = try ScheduleSlot(
            id: "s1", orgId: "demo", origin: .personal, title: "Lerngruppe", description: "Bibliothek",
            weekday: 2, start: XCTUnwrap(TimeOfDay(hour: 9, minute: 0)), end: XCTUnwrap(TimeOfDay(hour: 10, minute: 30))
        )
        let event = Event(
            id: "e1", orgId: "demo", title: "Umzug", location: "Musterstadt", start: self.moment,
            end: self.moment.addingTimeInterval(3_600), mkdate: self.moment, chdate: self.moment
        )
        let bundle = ExportBundle(
            version: DSGVODataExporter.formatVersion, exportedAt: self.moment, orgId: "demo",
            userProfile: nil, courseMemberships: [], timetableEntries: [slot], personalEvents: [event],
            messages: [], openedFiles: [], appSettings: ExportedAppSettings(matomoOptIn: false)
        )

        let cards = self.cards(buildPages(from: bundle))

        XCTAssertEqual(cards.map(\.title).prefix(2), ["Lerngruppe", "Umzug"])
        XCTAssertEqual(cards.first?.rows.map(\.value).suffix(3), ["09:00", "10:30", "Bibliothek"])
        XCTAssertEqual(cards.dropFirst().first?.rows.last?.value, "Musterstadt")
    }

    func test_pages_showWhomThePersonHid() throws {
        let bundle = ExportBundle(
            version: DSGVODataExporter.formatVersion, exportedAt: self.moment, orgId: "demo",
            userProfile: nil, courseMemberships: [], messages: [], openedFiles: [],
            hiddenAuthors: [
                ExportedHiddenAuthor(id: "u7", name: "Erika Beispiel", hiddenAt: self.moment),
                ExportedHiddenAuthor(id: "u8", name: nil, hiddenAt: self.moment)
            ],
            appSettings: ExportedAppSettings(matomoOptIn: false)
        )

        let pages = buildPages(from: bundle)
        let cards = self.cards(pages)

        XCTAssertEqual(cards.first { $0.id == "u7" }?.title, "Erika Beispiel")
        XCTAssertEqual(cards.first { $0.id == "u8" }?.rows.first?.value, "u8")
        XCTAssertTrue(try self.cover(pages).totals.contains { $0.count == 2 })
    }

    func test_cover_countsTheCoursesAwaitingAPlace() throws {
        let waiting = PendingEnrolment(
            courseId: "c9", courseTitle: "Warteliste Statistik", startedAt: self.moment, lastCheckedAt: nil
        )

        let cover = try cover(self.pages(enrolments: [waiting]))

        XCTAssertEqual(
            cover.totals.count, 10,
            "profile, courses, own dates, messages, files, Blubber, forum, hidden people, enrolments, settings"
        )
        XCTAssertEqual(cover.totals.dropLast().last?.count, 1, "the enrolments sit before the settings")
    }

    func test_cover_namesTheCalendarKeyAndTheDisplayStateAsLeftOut() throws {
        let cover = try cover(self.pages())

        let reasons = cover.exclusions.map(\.reason)
        XCTAssertEqual(cover.exclusions.count, 9)
        XCTAssertTrue(reasons.allSatisfy { !$0.isEmpty }, "every exclusion carries its reason")
    }

    func test_pages_showTheAwaitedCourseWithBothDates() {
        let waiting = PendingEnrolment(
            courseId: "c9",
            courseTitle: "Warteliste Statistik",
            startedAt: self.moment,
            lastCheckedAt: self.moment.addingTimeInterval(3_600)
        )

        let card = self.cards(self.pages(enrolments: [waiting])).first { $0.id == "c9" }

        XCTAssertEqual(card?.title, "Warteliste Statistik")
        XCTAssertEqual(card?.rows.count, 3, "course id, enrolled on, last checked")
    }

    func test_pages_leaveOutTheCheckThatNeverHappened() {
        let waiting = PendingEnrolment(
            courseId: "c9", courseTitle: "Warteliste Statistik", startedAt: self.moment, lastCheckedAt: nil
        )

        let card = self.cards(self.pages(enrolments: [waiting])).first { $0.id == "c9" }

        XCTAssertEqual(card?.rows.count, 2, "no empty row before the first look")
    }

    func test_settingsCard_showsEverySwitch() {
        let settings = ExportedAppSettings(
            matomoOptIn: true,
            appearance: "dark",
            colorSchemeId: "forest",
            lowBarrierMode: true,
            deviceSearchEnabled: false,
            followStudIpLanguage: true,
            notificationsEnabled: true,
            backgroundSyncEnabled: false,
            sessionRemindersEnabled: true,
            sessionReminderLeadMinutes: 30,
            pinnedCourseIds: ["c1", "c2"]
        )

        let card = self.cards(self.pages(settings: settings)).first { $0.id == "app-settings" }
        let values = card?.rows.map(\.value) ?? []

        XCTAssertEqual(card?.rows.count, 11, "ten switches plus the reminder lead time")
        XCTAssertTrue(values.contains("dark"))
        XCTAssertTrue(values.contains("forest"))
        XCTAssertTrue(values.contains("30"))
        XCTAssertTrue(values.contains("c1, c2"))
    }

    func test_settingsCard_dropsTheLeadTimeWhenRemindersAreOff() {
        let card = self.cards(self.pages()).first { $0.id == "app-settings" }

        XCTAssertEqual(card?.rows.count, 10)
    }
}
