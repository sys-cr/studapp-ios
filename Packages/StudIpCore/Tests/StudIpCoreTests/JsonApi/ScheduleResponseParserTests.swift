//
//  ScheduleResponseParserTests.swift
//  StudIpCore / Tests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for the heterogeneous schedule response
//  (`/users/{id}/schedule`).
//

@testable import StudIpCore
import XCTest

final class ScheduleResponseParserTests: StudIpTestCase {
    // MARK: - Schedule (heterogeneous)

    func test_parseSchedule_separatesPersonalAndCourseCycles() throws {
        let json = #"""
        {
          "data": [
            {
              "type": "schedule-entries",
              "id": "se-1",
              "attributes": {
                "title": "Lerngruppe",
                "description": "Bib 3.OG",
                "start": "14:00",
                "end": "16:00",
                "weekday": 2,
                "color": "5D3DC0"
              }
            },
            {
              "type": "seminar-cycle-dates",
              "id": "scd-1",
              "attributes": {
                "title": "INF-1101 Algorithmen",
                "description": "Vorlesung",
                "start": "08:15",
                "end": "09:45",
                "weekday": 1,
                "recurrence": {
                  "FREQ":     "WEEKLY",
                  "INTERVAL": 1,
                  "DTSTART":  "2026-04-15T08:15:00Z",
                  "UNTIL":    "2026-07-12T09:45:00Z"
                },
                "locations": ["Hörsaal 3"]
              },
              "relationships": {
                "owner": {
                  "data": { "type": "courses", "id": "course-42" }
                }
              }
            }
          ]
        }
        """#
        let data = try XCTUnwrap(json.data(using: .utf8))

        let response = try JsonApiClient.parseScheduleResponse(data: data)

        XCTAssertEqual(response.personalEntries.count, 1)
        XCTAssertEqual(response.personalEntries.first?.id, "se-1")
        XCTAssertEqual(response.personalEntries.first?.title, "Lerngruppe")
        XCTAssertEqual(response.personalEntries.first?.weekday, 2)
        XCTAssertEqual(response.personalEntries.first?.color, "5D3DC0")

        XCTAssertEqual(response.courseCycles.count, 1)
        XCTAssertEqual(response.courseCycles.first?.cycle.id, "scd-1")
        XCTAssertEqual(response.courseCycles.first?.cycle.title, "INF-1101 Algorithmen")
        XCTAssertEqual(response.courseCycles.first?.cycle.locations, ["Hörsaal 3"])
        XCTAssertEqual(response.courseCycles.first?.courseId, "course-42")
    }

    func test_parseSchedule_emptyData() throws {
        let json = #"{ "data": [] }"#
        let data = try XCTUnwrap(json.data(using: .utf8))
        let response = try JsonApiClient.parseScheduleResponse(data: data)
        XCTAssertEqual(response.personalEntries, [])
        XCTAssertEqual(response.courseCycles.count, 0)
    }

    func test_parseSchedule_unknownTypeIsSkipped() throws {
        // Defensive: future Stud.IP versions may add more types – the
        // app must not crash but silently skip unknown items.
        let json = #"""
        {
          "data": [
            { "type": "future-resource", "id": "x", "attributes": { "title": "?" } },
            {
              "type": "schedule-entries",
              "id": "se-1",
              "attributes": {
                "title": "Sport",
                "start": "07:00",
                "end": "08:00",
                "weekday": 6,
                "color": ""
              }
            }
          ]
        }
        """#
        let data = try XCTUnwrap(json.data(using: .utf8))
        let response = try JsonApiClient.parseScheduleResponse(data: data)
        XCTAssertEqual(response.personalEntries.count, 1)
        XCTAssertEqual(response.personalEntries.first?.id, "se-1")
    }

    func test_parseSchedule_missingDataArray_throws() throws {
        let json = #"{ "errors": [{ "status": "401" }] }"#
        let data = try XCTUnwrap(json.data(using: .utf8))
        XCTAssertThrowsError(try JsonApiClient.parseScheduleResponse(data: data)) { error in
            guard let apiError = error as? JsonApiError else {
                return XCTFail("Erwarteter JsonApiError, bekommen: \(error)")
            }
            XCTAssertEqual(apiError.code, "decode")
        }
    }
}
