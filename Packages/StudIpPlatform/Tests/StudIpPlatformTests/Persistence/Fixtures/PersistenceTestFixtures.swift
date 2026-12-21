//
//  PersistenceTestFixtures.swift
//  StudIpPlatform / Tests / Persistence / Fixtures
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Reusable builders + fixture data for the persistence tests.
//

import Foundation
import StudIpCore

enum PersistenceTestFixtures {

    // MARK: - Organizations

    static let devOrg: Organization = Organization(
        id: "dev",
        title: "Entwicklungs-Hochschule",
        shortTitle: "DEV",
        jsonApiBaseUrl:     URL(string: "http://localhost:8062/jsonapi.php/v1/")!,
        oauth2AuthorizeUrl: URL(string: "http://localhost:8062/dispatch.php/api/oauth2/authorize")!,
        oauth2TokenUrl:     URL(string: "http://localhost:8062/dispatch.php/api/oauth2/token")!,
        oauth2ClientId: "1",
        oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
        oauth2Scopes: ["api"],
        studipVersion: "6.2.0",
        features: ["courses", "semesters", "news", "events", "folders", "file-refs", "users"]
    )

    static let nordOrg: Organization = Organization(
        id: "nord",
        title: "Universität Nordstadt",
        shortTitle: "NORD",
        jsonApiBaseUrl:     URL(string: "https://studip.uni-nord.example/jsonapi.php/v1/")!,
        oauth2AuthorizeUrl: URL(string: "https://studip.uni-nord.example/oauth2/authorize")!,
        oauth2TokenUrl:     URL(string: "https://studip.uni-nord.example/oauth2/token")!,
        oauth2ClientId: "nord-client",
        oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
        oauth2Scopes: ["api"],
        studipVersion: "6.2.0",
        features: ["courses", "semesters", "news", "events", "folders", "file-refs", "users"]
    )

    // MARK: - Sessions

    /// Fresh session, just now (`now` = now).
    static func freshSession(
        for org: Organization = devOrg,
        subClaim: String? = nil,
        now: Date = Date()
    ) throws -> SessionState {
        try SessionState.fresh(from: org, subClaim: subClaim, now: now)
    }

    // MARK: - Sync operations

    static func idleSync(
        orgId: String = devOrg.id,
        resource: SyncResource,
        now: Date = Date()
    ) -> SyncOperation {
        SyncOperation(
            orgId: orgId,
            resource: resource,
            lastSuccessAt: nil,
            lastAttemptAt: now,
            filterUpdatedSince: nil,
            status: .idle,
            failureReason: nil,
            failureCount: 0
        )
    }

    static func successfulSync(
        orgId: String = devOrg.id,
        resource: SyncResource,
        successAt: Date
    ) -> SyncOperation {
        SyncOperation(
            orgId: orgId,
            resource: resource,
            lastSuccessAt: successAt,
            lastAttemptAt: successAt,
            filterUpdatedSince: successAt,
            status: .idle,
            failureReason: nil,
            failureCount: 0
        )
    }

    // MARK: - Announcements 

    static func announcement(
        id: String,
        orgId: String = devOrg.id,
        seminarId: String? = nil,
        topic: String = "Topic",
        bodyHtml: String = "<p>x</p>",
        bodyPlain: String = "x",
        mkdate: Date = Date(timeIntervalSince1970: 1_700_000_000),
        chdate: Date = Date(timeIntervalSince1970: 1_700_000_000),
        expire: Date? = nil
    ) -> Announcement {
        Announcement(
            id: id,
            orgId: orgId,
            seminarId: seminarId,
            topic: topic,
            bodyHtml: bodyHtml,
            bodyPlain: bodyPlain,
            mkdate: mkdate,
            chdate: chdate,
            expire: expire
        )
    }

    // MARK: - Events 

    static func event(
        id: String,
        orgId: String = devOrg.id,
        courseId: String? = nil,
        title: String = "Termin",
        location: String? = nil,
        categories: [String] = [],
        start: Date = Date(timeIntervalSince1970: 1_700_000_000),
        end: Date = Date(timeIntervalSince1970: 1_700_003_600),
        isCancelled: Bool = false
    ) -> Event {
        Event(
            id: id,
            orgId: orgId,
            courseId: courseId,
            title: title,
            descriptionHtml: "",
            descriptionPlain: "",
            location: location,
            categories: categories,
            start: start,
            end: end,
            mkdate: start,
            chdate: start,
            isCancelled: isCancelled
        )
    }

    // MARK: - Shared timestamps

    static let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: - User profile

    static func userProfile(
        orgId: String = devOrg.id,
        givenName: String = "Max",
        familyName: String = "Mustermann",
        role: GlobalRole = .autor
    ) -> UserProfile {
        UserProfile(
            id: "deadbeef",
            orgId: orgId,
            username: "dev_student",
            formattedName: "Max Mustermann",
            givenName: givenName,
            familyName: familyName,
            role: role,
            email: "max@example.com"
        )
    }

    // MARK: - Courses

    static func course(
        id: String,
        orgId: String = devOrg.id,
        semesterId: String? = nil,
        title: String = "Kurs",
        subtitle: String? = nil,
        number: String? = nil,
        colorGroup: Int? = nil
    ) -> Course {
        Course(
            id: id,
            orgId: orgId,
            semesterId: semesterId,
            title: title,
            subtitle: subtitle,
            number: number,
            colorGroup: colorGroup
        )
    }

    // MARK: - Files

    static func fileRef(
        id: String,
        orgId: String = devOrg.id,
        folderId: String = "folder-1",
        name: String = "Datei.pdf",
        filesize: Int64 = 1_024,
        mimeType: String = "application/pdf",
        downloadUrl: String? = nil,
        ownerId: String? = nil,
        lastOpenedAt: Date? = nil,
        mkdate: Date = fixedDate
    ) -> FileRef {
        FileRef(
            id: id,
            orgId: orgId,
            folderId: folderId,
            name: name,
            filesize: filesize,
            mimeType: mimeType,
            downloadUrl: downloadUrl,
            ownerId: ownerId,
            lastOpenedAt: lastOpenedAt,
            mkdate: mkdate,
            chdate: mkdate
        )
    }

    static func folder(
        id: String,
        orgId: String = devOrg.id,
        parentId: String? = nil,
        rangeId: String? = nil,
        rangeType: String? = nil,
        name: String = "Ordner"
    ) -> Folder {
        Folder(
            id: id,
            orgId: orgId,
            parentId: parentId,
            rangeId: rangeId,
            rangeType: rangeType,
            folderType: "StandardFolder",
            name: name,
            mkdate: fixedDate,
            chdate: fixedDate
        )
    }

    // MARK: - Messages

    static func message(
        id: String,
        orgId: String = devOrg.id,
        subject: String = "Betreff",
        bodyHtml: String = "<p>x</p>",
        bodyPlain: String = "x",
        senderId: String? = nil,
        isRead: Bool = false,
        mkdate: Date = fixedDate
    ) -> Message {
        Message(
            id: id,
            orgId: orgId,
            subject: subject,
            bodyHtml: bodyHtml,
            bodyPlain: bodyPlain,
            senderId: senderId,
            isRead: isRead,
            mkdate: mkdate,
            chdate: mkdate
        )
    }

    // MARK: - Semesters

    static func semester(
        id: String,
        orgId: String = devOrg.id,
        title: String = "Semester",
        token: String = "",
        start: Date = Date(timeIntervalSince1970: 1_775_001_600),
        end: Date = Date(timeIntervalSince1970: 1_790_726_400),
        startOfLectures: Date = Date(timeIntervalSince1970: 1_775_520_000),
        endOfLectures: Date = Date(timeIntervalSince1970: 1_784_419_200),
        isCurrent: Bool = false
    ) -> Semester {
        Semester(
            id: id,
            orgId: orgId,
            title: title,
            token: token,
            start: start,
            end: end,
            startOfLectures: startOfLectures,
            endOfLectures: endOfLectures,
            isCurrent: isCurrent
        )
    }

    // MARK: - Schedule slots

    static func time(_ hour: Int, _ minute: Int) -> TimeOfDay {
        guard let value = TimeOfDay(hour: hour, minute: minute) else {
            preconditionFailure("invalid fixture time")
        }
        return value
    }

    static func defaultRecurrence(exdates: [Date] = []) -> WeeklyRecurrence {
        WeeklyRecurrence(
            interval: 1,
            dtstart: Date(timeIntervalSince1970: 1_744_617_600),
            until: Date(timeIntervalSince1970: 1_752_537_600),
            exdates: exdates
        )
    }

    static func personalSlot(
        id: String,
        orgId: String = devOrg.id,
        title: String = "Slot",
        weekday: Int = 1,
        start: TimeOfDay = time(10, 0),
        end: TimeOfDay = time(11, 30),
        colorHex: String? = nil
    ) -> ScheduleSlot {
        ScheduleSlot(
            id: id,
            orgId: orgId,
            origin: .personal,
            title: title,
            weekday: weekday,
            start: start,
            end: end,
            colorHex: colorHex
        )
    }

    static func courseSlot(
        id: String,
        orgId: String = devOrg.id,
        courseId: String,
        title: String = "Veranstaltung",
        weekday: Int,
        start: TimeOfDay = time(10, 15),
        end: TimeOfDay = time(11, 45),
        recurrence: WeeklyRecurrence? = nil,
        locations: [String] = []
    ) -> ScheduleSlot {
        ScheduleSlot(
            id: id,
            orgId: orgId,
            origin: .course(courseId: courseId),
            title: title,
            weekday: weekday,
            start: start,
            end: end,
            recurrence: recurrence,
            locations: locations
        )
    }
}
