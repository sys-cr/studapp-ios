// DSGVOExportSettingsTests.swift
// StudIpCoreTests / Privacy
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Art. 15 covers the choices the person made in the app and the courses
// this device is waiting on, not only the content fetched from Stud.IP.

@testable import StudIpCore
import XCTest

final class DSGVOExportSettingsTests: StudIpTestCase {
    private let moment = Date(timeIntervalSince1970: 1_800_000_000)

    private func bundle(
        settings: ExportedAppSettings,
        enrolments: [PendingEnrolment] = []
    ) -> ExportBundle {
        ExportBundle(
            version: DSGVODataExporter.formatVersion,
            exportedAt: self.moment,
            orgId: "demo",
            userProfile: nil,
            courseMemberships: [],
            messages: [],
            openedFiles: [],
            pendingEnrolments: enrolments,
            appSettings: settings
        )
    }

    func test_bundle_carriesEverySwitchThePersonSet() throws {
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

        let data = try DSGVODataExporter.encodeJSON(bundle: self.bundle(settings: settings))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let stored = try XCTUnwrap(json["appSettings"] as? [String: Any])

        XCTAssertEqual(stored["appearance"] as? String, "dark")
        XCTAssertEqual(stored["colorSchemeId"] as? String, "forest")
        XCTAssertEqual(stored["lowBarrierMode"] as? Bool, true)
        XCTAssertEqual(stored["deviceSearchEnabled"] as? Bool, false)
        XCTAssertEqual(stored["followStudIpLanguage"] as? Bool, true)
        XCTAssertEqual(stored["notificationsEnabled"] as? Bool, true)
        XCTAssertEqual(stored["backgroundSyncEnabled"] as? Bool, false)
        XCTAssertEqual(stored["sessionRemindersEnabled"] as? Bool, true)
        XCTAssertEqual(stored["sessionReminderLeadMinutes"] as? Int, 30)
        XCTAssertEqual(stored["pinnedCourseIds"] as? [String], ["c1", "c2"])
        XCTAssertEqual(stored["matomoOptIn"] as? Bool, true)
    }

    func test_bundle_carriesTheCoursesAwaitingAPlace() throws {
        let waiting = PendingEnrolment(
            courseId: "c9",
            courseTitle: "Warteliste Statistik",
            startedAt: self.moment,
            lastCheckedAt: self.moment.addingTimeInterval(3_600)
        )

        let data = try DSGVODataExporter.encodeJSON(
            bundle: self.bundle(settings: ExportedAppSettings(matomoOptIn: false), enrolments: [waiting])
        )
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let rows = try XCTUnwrap(json["pendingEnrolments"] as? [[String: Any]])

        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?["courseId"] as? String, "c9")
        XCTAssertEqual(rows.first?["courseTitle"] as? String, "Warteliste Statistik")
        XCTAssertNotNil(rows.first?["startedAt"])
        XCTAssertNotNil(rows.first?["lastCheckedAt"])
    }

    func test_bundle_carriesWhomThePersonHid() throws {
        let bundle = ExportBundle(
            version: DSGVODataExporter.formatVersion, exportedAt: self.moment, orgId: "demo",
            userProfile: nil, courseMemberships: [], messages: [], openedFiles: [],
            hiddenAuthors: [ExportedHiddenAuthor(id: "u7", name: "Erika Beispiel", hiddenAt: self.moment)],
            appSettings: ExportedAppSettings(matomoOptIn: false)
        )

        let data = try DSGVODataExporter.encodeJSON(bundle: bundle)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let row = try XCTUnwrap((json["hiddenAuthors"] as? [[String: Any]])?.first)

        XCTAssertEqual(row["id"] as? String, "u7")
        XCTAssertEqual(row["name"] as? String, "Erika Beispiel")
        XCTAssertEqual(row["hiddenAt"] as? String, "2027-01-15T08:00:00Z")
    }

    func test_bundle_withoutAnyOfThisStaysEmptyRatherThanAbsent() throws {
        let data = try DSGVODataExporter.encodeJSON(
            bundle: self.bundle(settings: ExportedAppSettings(matomoOptIn: false))
        )
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(json["version"] as? Int, DSGVODataExporter.formatVersion)
        XCTAssertEqual((json["pendingEnrolments"] as? [[String: Any]])?.isEmpty, true)
        let stored = try XCTUnwrap(json["appSettings"] as? [String: Any])
        XCTAssertEqual(stored["appearance"] as? String, "system")
        XCTAssertNil(stored["colorSchemeId"])
        XCTAssertEqual(stored["pinnedCourseIds"] as? [String], [])
    }
}
