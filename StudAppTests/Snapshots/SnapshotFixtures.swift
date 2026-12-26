//
//  SnapshotFixtures.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import Foundation
@testable import StudApp
import StudIpCore

/// Fixture data for the reference renders.
///
/// One anchor for everything: ``pinnedNow``, which the render pins into the
/// environment. Relative timestamps bucket against it, so "2 hours ago" stays
/// "2 hours ago", and events are dated from it too, so their section headers
/// keep the same weekday and date.
///
/// Anchoring events to the real *tomorrow* instead does not work, even though
/// it keeps them reliably in the future: the header spells out the date, so
/// every image holding an event went stale the next midnight.
enum SnapshotFixtures {
    static let orgId = "uni-nord"

    /// The instant relative timestamps are rendered against.
    static let pinnedNow = Date(timeIntervalSince1970: 1_789_000_000)

    private static func hoursBeforeNow(_ hours: Double) -> Date {
        self.pinnedNow.addingTimeInterval(-hours * 3_600)
    }

    /// The day after ``pinnedNow``, at the given UTC wall-clock time.
    private static func tomorrowAt(_ hour: Int, _ minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: self.pinnedNow) ?? self.pinnedNow
        return calendar.date(
            bySettingHour: hour, minute: minute, second: 0, of: tomorrow
        ) ?? tomorrow
    }

    // MARK: - Courses

    static let semester = Semester(
        id: "sem-2026-w",
        orgId: orgId,
        title: "Wintersemester 2026/27",
        start: hoursBeforeNow(24 * 30),
        end: hoursBeforeNow(-24 * 120),
        startOfLectures: hoursBeforeNow(24 * 14),
        endOfLectures: hoursBeforeNow(-24 * 100),
        isCurrent: true
    )

    static let courses: [CourseListItem] = [
        .init(
            id: "c1",
            title: "Einführung in die Medieninformatik",
            lecturers: "Prof. Dr. Anke Brandt",
            semesterLabel: "Wintersemester 2026/27",
            unreadAnnouncementCount: 2,
            monogram: "EM",
            colorGroup: 1
        ),
        .init(
            id: "c2",
            title: "Datenbanksysteme II",
            lecturers: "Dr. Jonas Weber",
            semesterLabel: "Wintersemester 2026/27",
            unreadAnnouncementCount: 0,
            monogram: "DB",
            colorGroup: 3
        ),
        .init(
            id: "c3",
            title: "Empirische Methoden der Sozialforschung",
            lecturers: "Prof. Dr. Miriam Kessler",
            semesterLabel: "Wintersemester 2026/27",
            unreadAnnouncementCount: 5,
            monogram: "EM",
            colorGroup: 5
        )
    ]

    // MARK: - Events

    static let events: [Event] = [
        Event(
            id: "e1",
            orgId: orgId,
            courseId: "c1",
            title: "Einführung in die Medieninformatik",
            location: "Gebäude 1101, Raum A310",
            categories: ["Vorlesung"],
            start: tomorrowAt(8, 15),
            end: tomorrowAt(9, 45),
            mkdate: hoursBeforeNow(240),
            chdate: hoursBeforeNow(240)
        ),
        Event(
            id: "e2",
            orgId: orgId,
            courseId: "c2",
            title: "Datenbanksysteme II",
            location: "Gebäude 3403, Raum 012",
            categories: ["Übung"],
            start: tomorrowAt(10, 0),
            end: tomorrowAt(11, 30),
            mkdate: hoursBeforeNow(240),
            chdate: hoursBeforeNow(240)
        ),
        Event(
            id: "e3",
            orgId: orgId,
            courseId: "c3",
            title: "Empirische Methoden der Sozialforschung",
            location: "Gebäude 1502, Hörsaal II",
            categories: ["Seminar"],
            start: tomorrowAt(14, 30),
            end: tomorrowAt(16, 0),
            mkdate: hoursBeforeNow(240),
            chdate: hoursBeforeNow(240)
        )
    ]

    // MARK: - Messages

    static let messages: [Message] = [
        Message(
            id: "m1",
            orgId: orgId,
            subject: "Raumänderung für die Übung am Donnerstag",
            bodyHtml: "",
            bodyPlain: "",
            senderId: "u-weber",
            senderName: "Studienbüro Informatik",
            isRead: false,
            mkdate: hoursBeforeNow(2),
            chdate: hoursBeforeNow(2)
        ),
        Message(
            id: "m2",
            orgId: orgId,
            subject: "Abgabefrist Projektbericht verlängert",
            bodyHtml: "",
            bodyPlain: "",
            senderId: "u-brandt",
            senderName: "Prüfungsamt",
            isRead: false,
            mkdate: hoursBeforeNow(26),
            chdate: hoursBeforeNow(26)
        ),
        Message(
            id: "m3",
            orgId: orgId,
            subject: "Rückmeldung zur Hausarbeit",
            bodyHtml: "",
            bodyPlain: "",
            senderId: "u-kessler",
            senderName: "Ada Lovelace",
            isRead: true,
            mkdate: hoursBeforeNow(72),
            chdate: hoursBeforeNow(72)
        )
    ]

    // MARK: - Files

    static let files: [FileRef] = [
        FileRef(
            id: "f1",
            orgId: orgId,
            folderId: "fo1",
            name: "Vorlesung-01-Grundlagen.pdf",
            filesize: 2_400_000,
            mimeType: "application/pdf",
            mkdate: hoursBeforeNow(30),
            chdate: hoursBeforeNow(30)
        ),
        FileRef(
            id: "f2",
            orgId: orgId,
            folderId: "fo1",
            name: "Uebungsblatt-03.pdf",
            filesize: 180_000,
            mimeType: "application/pdf",
            mkdate: hoursBeforeNow(50),
            chdate: hoursBeforeNow(50)
        ),
        FileRef(
            id: "f3",
            orgId: orgId,
            folderId: "fo2",
            name: "Datensatz-Erhebung.csv",
            filesize: 96_000,
            mimeType: "text/csv",
            mkdate: hoursBeforeNow(96),
            chdate: hoursBeforeNow(96)
        )
    ]

    // MARK: - Home

    static let announcements: [Announcement] = [
        Announcement(
            id: "a1",
            orgId: orgId,
            topic: "Bibliothek: geänderte Öffnungszeiten",
            bodyHtml: "",
            bodyPlain: "Die Bibliothek öffnet in der vorlesungsfreien Zeit erst um 10 Uhr.",
            mkdate: hoursBeforeNow(5),
            chdate: hoursBeforeNow(5)
        ),
        Announcement(
            id: "a2",
            orgId: orgId,
            topic: "Rückmeldung zum Sommersemester",
            bodyHtml: "",
            bodyPlain: "Die Rückmeldefrist endet am 15. Februar.",
            mkdate: hoursBeforeNow(28),
            chdate: hoursBeforeNow(28)
        )
    ]

    static let recentFiles: [HomeRecentFile] = [
        .init(id: "f1", title: "Vorlesung-01-Grundlagen.pdf", mimeType: "application/pdf", openedAt: hoursBeforeNow(3)),
        .init(id: "f2", title: "Uebungsblatt-03.pdf", mimeType: "application/pdf", openedAt: hoursBeforeNow(27))
    ]

    static var homeState: HomeCoverState {
        var state = HomeCoverState()
        state.todayEvents = Array(self.events.prefix(2))
        state.topAnnouncements = self.announcements
        state.recentFiles = self.recentFiles
        state.topUnreadMessages = Array(self.messages.prefix(2))
        state.totalUnreadMessagesCount = 4
        state.totalUnreadAnnouncementsCount = 3
        return state
    }

    // MARK: - Timetable

    /// A week template with a fixed "today" column: the model carries the
    /// highlight, so the render does not depend on the day the run happens.
    static var scheduleWeek: ScheduleWeekRenderModel {
        func block(
            _ id: String, _ title: String, _ room: String,
            _ from: Int, _ to: Int, _ colour: Int, interval: Int = 1
        ) -> ScheduleWeekRenderModel.Block {
            .init(
                id: id,
                title: title,
                location: room,
                startMinutes: from,
                endMinutes: to,
                colorGroup: colour,
                weekInterval: interval,
                voiceOverLabel: title
            )
        }
        return ScheduleWeekRenderModel(
            state: .loaded,
            days: [
                .init(weekday: 1, dayShort: "Mo", isToday: false, blocks: [
                    block("s1", "Medieninformatik", "1101 A310", 8 * 60 + 15, 9 * 60 + 45, 1),
                    block("s2", "Datenbanksysteme II", "3403 012", 14 * 60, 15 * 60 + 30, 3)
                ]),
                .init(weekday: 2, dayShort: "Di", isToday: false, blocks: [
                    block("s3", "Empirische Methoden", "1502 HS II", 10 * 60, 11 * 60 + 30, 5)
                ]),
                .init(weekday: 3, dayShort: "Mi", isToday: true, blocks: [
                    block("s4", "Medieninformatik Übung", "1101 B012", 12 * 60, 13 * 60 + 30, 1),
                    block("s5", "Kolloquium", "1101 A310", 16 * 60, 17 * 60 + 30, 7, interval: 2)
                ]),
                .init(weekday: 4, dayShort: "Do", isToday: false, blocks: [
                    block("s6", "Datenbanksysteme II", "3403 012", 9 * 60, 10 * 60 + 30, 3)
                ]),
                .init(weekday: 5, dayShort: "Fr", isToday: false, blocks: [])
            ]
        )
    }

    /// A week where courses share a slot, as alternating weeks do.
    static var overlappingWeek: ScheduleWeekRenderModel {
        func slot(_ id: String, _ title: String, _ from: Int, _ to: Int, weeks: Int = 1) -> ScheduleSlot? {
            guard let start = TimeOfDay(hour: from, minute: 0), let end = TimeOfDay(hour: to, minute: 0)
            else { return nil }
            return ScheduleSlot(
                id: id, orgId: "org", origin: .course(courseId: id), title: title, weekday: 1,
                start: start, end: end,
                recurrence: weeks == 1 ? nil : .init(interval: weeks, dtstart: self.pinnedNow, until: self.pinnedNow),
                locations: ["3403 012"]
            )
        }
        return ScheduleWeekProjection.project(
            slots: [
                slot("k1", "Datenbanksysteme", 10, 12, weeks: 2),
                slot("k2", "Medieninformatik", 10, 12, weeks: 2),
                slot("k3", "Kolloquium", 11, 13),
                slot("k4", "Empirische Methoden", 14, 16)
            ].compactMap(\.self),
            today: self.pinnedNow,
            calendar: Calendar(identifier: .gregorian),
            configuration: .init(
                courseColorLookup: { ["k1": 1, "k2": 3, "k3": 5, "k4": 7][$0] },
                voiceOverFormat: "%1$@, %2$@, %3$@, %4$@",
                weekdayShortSymbols: ["Mo", "Di", "Mi", "Do", "Fr"]
            )
        )
    }
}
