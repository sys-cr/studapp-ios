//
//  CourseTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Mapping JSON:API → Course domain
//  + membership color application + monogram heuristic + Codable
//  round-trip.
//

@testable import StudIpCore
import XCTest

final class CourseTests: StudIpTestCase {
    // MARK: - Resource → Domain

    func test_fromResource_mapsAllAttributes() {
        let resource = CourseResource(
            id: "c1",
            title: "Diskrete Mathematik I",
            subtitle: "Methoden und Werkzeuge",
            courseNumber: "INF26.042",
            courseType: 1,
            description: "<p>Pflicht</p>",
            location: "HS 1",
            miscellaneous: nil
        )

        let course = Course.from(
            resource: resource,
            orgId: "nord",
            semesterId: "ss26"
        )

        XCTAssertEqual(course.id, "c1")
        XCTAssertEqual(course.orgId, "nord")
        XCTAssertEqual(course.semesterId, "ss26")
        XCTAssertEqual(course.title, "Diskrete Mathematik I")
        XCTAssertEqual(course.subtitle, "Methoden und Werkzeuge")
        XCTAssertEqual(course.number, "INF26.042")
        XCTAssertEqual(course.courseType, 1)
        XCTAssertEqual(course.location, "HS 1")
        XCTAssertNil(course.colorGroup, "Colour group is unknown until the membership sync runs")
    }

    func test_fromResource_sanitizesHtmlDescription() {
        let resource = CourseResource(
            id: "c2",
            title: "Sicherheit",
            description: "<p>Pflicht</p><script>alert(1)</script>"
        )

        let course = Course.from(resource: resource, orgId: "nord")

        XCTAssertFalse(course.descriptionHtml.lowercased().contains("script"))
        XCTAssertFalse(course.descriptionHtml.contains("alert"))
        XCTAssertTrue(course.descriptionHtml.contains("<p>Pflicht</p>"))
        XCTAssertEqual(course.descriptionPlain, "Pflicht")
    }

    func test_fromResource_handlesMissingOptionals() {
        let resource = CourseResource(
            id: "c3",
            title: "Minimal"
        )

        let course = Course.from(resource: resource, orgId: "nord")

        XCTAssertNil(course.subtitle)
        XCTAssertNil(course.number)
        XCTAssertNil(course.location)
        XCTAssertEqual(course.descriptionHtml, "")
        XCTAssertEqual(course.descriptionPlain, "")
    }

    // MARK: - Decoder (kebab-case coding keys)

    func test_fromResource_resolvesSemesterFromStartSemesterRelationship() {
        // On `GET /courses/{id}` (single-course fetch without
        // path context) the caller has no semester-ID override on hand.
        // `Course.from` must then use the `start-semester` relationship
        // as a fallback so CourseDetailView can show the semester on a
        // cold start (cross-tab jump from EventDetail) without waiting
        // for the course-list sync.
        let resource = CourseResource(
            id: "c1",
            title: "Diskrete Mathematik I",
            startSemesterId: "ss26"
        )

        let course = Course.from(resource: resource, orgId: "nord")

        XCTAssertEqual(course.semesterId, "ss26")
    }

    func test_fromResource_explicitSemesterIdOverridesRelationship() {
        // Path context (`?filter[semester]=…`) takes precedence over the
        // resource relationship – the caller knows exactly which
        // semester it filters.
        let resource = CourseResource(
            id: "c1",
            title: "T",
            startSemesterId: "ss-from-resource"
        )

        let course = Course.from(
            resource: resource,
            orgId: "nord",
            semesterId: "ss-from-path"
        )

        XCTAssertEqual(course.semesterId, "ss-from-path")
    }

    func test_decoder_translatesKebabCaseKeys() throws {
        // Wire snapshot of `GET /jsonapi.php/v1/courses/{id}` –
        // Stud.IP's `Course.php` schema emits kebab-case
        // (`course-number`, `course-type`).
        let json = """
        {
          "id": "c1",
          "title": "Diskrete Mathematik I",
          "subtitle": "Methoden und Werkzeuge",
          "course-number": "INF26.042",
          "course-type": 1,
          "description": "<p>Pflicht</p>",
          "location": "HS 1",
          "miscellaneous": null
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        let resource = try decoder.decode(CourseResource.self, from: json)

        XCTAssertEqual(resource.id, "c1")
        XCTAssertEqual(resource.courseNumber, "INF26.042")
        XCTAssertEqual(resource.courseType, 1)
        XCTAssertNil(resource.miscellaneous)
    }

    func test_decoder_studyGroupWithNullCourseType_decodesAsUnknown() throws {
        // Wire snapshot of a Stud.IP 6.x study group: no course number,
        // no course type.
        let json = """
        {
          "id": "sg1",
          "title": "Test Studiengruppe",
          "subtitle": null,
          "course-number": null,
          "course-type": null,
          "description": "Studiengruppen sind eine einfache Möglichkeit.",
          "location": null,
          "miscellaneous": null
        }
        """.data(using: .utf8)!

        let resource = try JSONDecoder().decode(CourseResource.self, from: json)

        XCTAssertEqual(resource.title, "Test Studiengruppe")
        XCTAssertNil(resource.courseNumber)
        XCTAssertEqual(resource.courseType, 0)
    }

    // MARK: - Study groups

    func test_decoder_studyGroupSemClass_marksStudyGroup() throws {
        // Flattened shape of `?include=sem-class`: the relationship id
        // lands as `sem-class-id`.
        let json = """
        { "id": "sg1", "title": "Test Studiengruppe", "course-type": null, "sem-class-id": "99" }
        """.data(using: .utf8)!

        let resource = try JSONDecoder().decode(CourseResource.self, from: json)

        XCTAssertTrue(resource.isStudyGroup)
        XCTAssertTrue(Course.from(resource: resource, orgId: "org").isStudyGroup)
    }

    func test_decoder_studyGroupDefaultAvatar_marksStudyGroupWithoutSemClass() throws {
        let json = """
        {
          "id": "sg2",
          "title": "Lerngruppe",
          "meta-avatar": {
            "customized": false,
            "small": "https://studip.example/assets/images/avatars/course/studygroup_small.webp"
          }
        }
        """.data(using: .utf8)!

        let resource = try JSONDecoder().decode(CourseResource.self, from: json)

        XCTAssertTrue(resource.isStudyGroup)
    }

    func test_decoder_regularCourse_isNotStudyGroup() throws {
        let json = """
        {
          "id": "c2",
          "title": "Test Lehrveranstaltung",
          "course-type": null,
          "sem-class-id": "1",
          "meta-avatar": {
            "customized": false,
            "small": "https://studip.example/assets/images/avatars/course/nobody_small.webp"
          }
        }
        """.data(using: .utf8)!

        let resource = try JSONDecoder().decode(CourseResource.self, from: json)

        XCTAssertFalse(resource.isStudyGroup)
        XCTAssertFalse(Course.from(resource: resource, orgId: "org").isStudyGroup)
    }

    func test_withColorGroup_keepsStudyGroupFlag() {
        let course = Course(id: "sg1", orgId: "org", title: "Lerngruppe", isStudyGroup: true)

        XCTAssertTrue(course.withColorGroup(3).isStudyGroup)
    }

    // MARK: - Course picture

    /// Decodes a course whose `meta.avatar` is `avatar` and maps it.
    private func courseWithAvatar(_ avatar: String) throws -> Course {
        let json = #"{"id": "c1", "title": "Analysis", "meta-avatar": \#(avatar)}"#
        let resource = try JSONDecoder().decode(CourseResource.self, from: Data(json.utf8))
        return Course.from(resource: resource, orgId: "org")
    }

    func test_avatar_takesTheMediumPictureFirst() throws {
        let course = try self.courseWithAvatar("""
        {"customized": true,
         "small": "https://studip.example/pictures/course/c1_small.webp",
         "medium": "https://studip.example/pictures/course/c1_medium.webp",
         "normal": "https://studip.example/pictures/course/c1_normal.webp"}
        """)

        XCTAssertEqual(course.avatarURL?.absoluteString, "https://studip.example/pictures/course/c1_medium.webp")
    }

    func test_avatar_fallsBackToTheOtherSizes() throws {
        let normal = try self.courseWithAvatar("""
        {"medium": " ", "normal": "https://studip.example/n.png", "small": "https://studip.example/s.png"}
        """)
        let small = try self.courseWithAvatar(#"{"medium": 7, "small": "https://studip.example/s.png"}"#)

        XCTAssertEqual(normal.avatarURL?.absoluteString, "https://studip.example/n.png")
        XCTAssertEqual(small.avatarURL?.absoluteString, "https://studip.example/s.png")
    }

    func test_avatar_defaultPicturesAreNone() throws {
        for name in ["nobody", "studygroup"] {
            let course = try self.courseWithAvatar("""
            {"customized": false,
             "small": "https://studip.example/assets/images/avatars/course/\(name)_small.webp",
             "medium": "https://studip.example/assets/images/avatars/course/\(name)_medium.webp"}
            """)
            XCTAssertNil(course.avatarURL, name)
        }
    }

    func test_avatar_missingOrMalformedGivesNone() throws {
        for avatar in ["null", "\"x\"", "{}", #"{"medium": " "}"#] {
            XCTAssertNil(try self.courseWithAvatar(avatar).avatarURL, avatar)
        }
    }

    func test_withColorGroup_keepsThePicture() throws {
        let course = try self.courseWithAvatar(#"{"medium": "https://studip.example/m.png"}"#)

        XCTAssertEqual(course.withColorGroup(3).avatarURL, course.avatarURL)
        XCTAssertNotNil(course.avatarURL)
    }

    // MARK: - Color group update

    func test_withColorGroup_returnsCopyWithNewColor() {
        let original = Course(
            id: "c1",
            orgId: "nord",
            semesterId: "ss26",
            title: "T",
            colorGroup: 0
        )

        let updated = original.withColorGroup(5)

        XCTAssertEqual(updated.colorGroup, 5)
        XCTAssertEqual(original.colorGroup, 0, "Original bleibt unverändert (immutable)")
        XCTAssertEqual(updated.id, original.id)
        XCTAssertEqual(updated.title, original.title)
    }

    func test_init_treatsOutOfRangeColorGroupAsUnknown() {
        let lower = Course(id: "c1", orgId: "nord", title: "T", colorGroup: -3)
        let upper = Course(id: "c2", orgId: "nord", title: "T", colorGroup: 99)

        XCTAssertNil(lower.colorGroup)
        XCTAssertNil(upper.colorGroup)
    }

    func test_init_keepsGroupZeroAsRealColor() {
        let course = Course(id: "c1", orgId: "nord", title: "T", colorGroup: 0)

        XCTAssertEqual(course.colorGroup, 0, "Group 0 is Stud.IP's first colour, not 'no choice'")
    }

    // MARK: - Monogram

    func test_monogram_singleWord() {
        let c = Course(id: "c", orgId: "nord", title: "Logik", colorGroup: 0)
        XCTAssertEqual(c.monogram, "L")
    }

    func test_monogram_twoWords() {
        let c = Course(id: "c", orgId: "nord", title: "Diskrete Mathematik", colorGroup: 0)
        XCTAssertEqual(c.monogram, "DM")
    }

    func test_monogram_handlesUmlautAndDash() {
        // Diacritics are folded to ASCII uppercase; "–" acts as a
        // separator → first word + word after the dash.
        let umlaut = Course(id: "u", orgId: "nord", title: "Übung", colorGroup: 0)
        let dashed = Course(id: "d", orgId: "nord", title: "Berechenbarkeit – Praktikum", colorGroup: 0)

        XCTAssertEqual(umlaut.monogram, "U")
        XCTAssertEqual(dashed.monogram, "BP")
        let long = Course(id: "l", orgId: "nord", title: "Logik \u{2014} Vertiefung", colorGroup: 0)
        XCTAssertEqual(long.monogram, "LV")
    }

    func test_monogram_emptyTitle_returnsQuestionMark() {
        let c = Course(id: "c", orgId: "nord", title: "", colorGroup: 0)
        XCTAssertEqual(c.monogram, "?")
    }

    // MARK: - Codable round-trip

    func test_codableRoundtrip() throws {
        let original = Course(
            id: "c1",
            orgId: "nord",
            semesterId: "ss26",
            title: "Diskrete Mathematik I",
            subtitle: "Methoden",
            number: "INF26.042",
            descriptionHtml: "<p>x</p>",
            descriptionPlain: "x",
            location: "HS 1",
            courseType: 1,
            colorGroup: 5
        )

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(original)
        let restored = try decoder.decode(Course.self, from: data)

        XCTAssertEqual(restored, original)
    }
}
