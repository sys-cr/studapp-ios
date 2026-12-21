//
//  UserProfileTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Mapping JSON:API → UserProfile domain
//  + initials heuristic + GlobalRole mapping + Codable round-trip.
//

@testable import StudIpCore
import XCTest

final class UserProfileTests: StudIpTestCase {
    // MARK: - Resource → Domain

    func test_fromResource_mapsAllAttributes() {
        let resource = UserMeResource(
            id: "deadbeef",
            username: "dev_student",
            formattedName: "Max Mustermann",
            givenName: "Max",
            familyName: "Mustermann",
            namePrefix: "Prof. Dr.",
            nameSuffix: "M.Sc.",
            permission: "autor",
            email: "max@example.com"
        )

        let profile = UserProfile.from(resource: resource, orgId: "nord")

        XCTAssertEqual(profile.id, "deadbeef")
        XCTAssertEqual(profile.orgId, "nord")
        XCTAssertEqual(profile.username, "dev_student")
        XCTAssertEqual(profile.formattedName, "Max Mustermann")
        XCTAssertEqual(profile.givenName, "Max")
        XCTAssertEqual(profile.familyName, "Mustermann")
        XCTAssertEqual(profile.namePrefix, "Prof. Dr.")
        XCTAssertEqual(profile.nameSuffix, "M.Sc.")
        XCTAssertEqual(profile.role, .autor)
        XCTAssertEqual(profile.email, "max@example.com")
    }

    func test_fromResource_trimsEmptyOptionalStrings() {
        // The Stud.IP server often sends `""` instead of `null` for empty fields.
        let resource = UserMeResource(
            id: "x",
            username: "u",
            formattedName: "Max Mustermann",
            givenName: "Max",
            familyName: "Mustermann",
            namePrefix: "  ",
            nameSuffix: "",
            permission: "user",
            email: ""
        )

        let profile = UserProfile.from(resource: resource, orgId: "nord")

        XCTAssertNil(profile.namePrefix)
        XCTAssertNil(profile.nameSuffix)
        XCTAssertNil(profile.email)
    }

    // MARK: - Decoder (kebab-case)

    func test_decoder_translatesKebabCaseKeys() throws {
        let json = """
        {
          "id": "deadbeef",
          "username": "dev_student",
          "formatted-name": "Max Mustermann",
          "family-name": "Mustermann",
          "given-name": "Max",
          "name-prefix": "",
          "name-suffix": "",
          "permission": "autor",
          "email": "max@example.com"
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        let resource = try decoder.decode(UserMeResource.self, from: json)

        XCTAssertEqual(resource.formattedName, "Max Mustermann")
        XCTAssertEqual(resource.familyName, "Mustermann")
        XCTAssertEqual(resource.givenName, "Max")
        XCTAssertEqual(resource.permission, "autor")
    }

    /// The whole path a `/users/me` document takes: `meta.avatar` reaches the profile.
    func test_avatarFromMeta_reachesTheProfile() throws {
        let document: [String: Any] = [
            "type": "users",
            "id": "deadbeef",
            "attributes": ["given-name": "Max", "family-name": "Mustermann"],
            // As Stud.IP sends it: `customized` is a bool next to the URLs.
            "meta": ["avatar": [
                "customized": true,
                "small": "https://studip.example/pictures/user/deadbeef_small.png",
                "medium": "https://studip.example/pictures/user/deadbeef_medium.png"
            ]]
        ]
        let resource = try JsonApiClient.decodeResource(UserMeResource.self, from: document)
        let profile = UserProfile.from(resource: resource, orgId: "demo")

        XCTAssertEqual(profile.avatarURL?.absoluteString, "https://studip.example/pictures/user/deadbeef_medium.png")
    }

    func test_missingAvatar_leavesTheInitials() throws {
        let document: [String: Any] = ["type": "users", "id": "deadbeef", "attributes": [:] as [String: Any]]
        let resource = try JsonApiClient.decodeResource(UserMeResource.self, from: document)

        XCTAssertNil(resource.avatarURL)
    }

    // MARK: - Initials

    func test_initials_combinesGivenAndFamilyName() {
        let profile = self.makeProfile(given: "Max", family: "Mustermann")
        XCTAssertEqual(profile.initials, "MM")
    }

    func test_initials_handlesUmlaut() {
        // Diacritics are folded to ASCII – same convention as
        // ``Course/monogram``.
        let profile = self.makeProfile(given: "Übung", family: "Müller")
        XCTAssertEqual(profile.initials, "UM")
    }

    func test_initials_fallbackToFormattedNameWhenNamesEmpty() {
        let profile = self.makeProfile(given: "", family: "", formatted: "Seminar-Demo")
        // First uppercase letter from formattedName: "S".
        XCTAssertEqual(profile.initials, "S")
    }

    func test_initials_fallbackToQuestionMarkWhenAllEmpty() {
        let profile = self.makeProfile(given: "", family: "", formatted: "")
        XCTAssertEqual(profile.initials, "?")
    }

    // MARK: - GlobalRole

    func test_globalRole_mapping() {
        XCTAssertEqual(GlobalRole.from(rawPermission: "root"), .root)
        XCTAssertEqual(GlobalRole.from(rawPermission: "admin"), .admin)
        XCTAssertEqual(GlobalRole.from(rawPermission: "dozent"), .dozent)
        XCTAssertEqual(GlobalRole.from(rawPermission: "tutor"), .tutor)
        XCTAssertEqual(GlobalRole.from(rawPermission: "autor"), .autor)
        XCTAssertEqual(GlobalRole.from(rawPermission: "user"), .user)
    }

    func test_globalRole_caseInsensitiveMapping() {
        XCTAssertEqual(GlobalRole.from(rawPermission: "DOZENT"), .dozent)
        XCTAssertEqual(GlobalRole.from(rawPermission: "Tutor"), .tutor)
    }

    func test_globalRole_unknownFallsBackToUser() {
        // Plugins / custom universities may set their own role strings
        // – defensive default is `user`, never a crash.
        XCTAssertEqual(GlobalRole.from(rawPermission: "moderator"), .user)
        XCTAssertEqual(GlobalRole.from(rawPermission: ""), .user)
    }

    func test_globalRole_hasAtLeast_respectsHierarchy() {
        XCTAssertTrue(GlobalRole.dozent.hasAtLeast(.tutor))
        XCTAssertTrue(GlobalRole.dozent.hasAtLeast(.dozent))
        XCTAssertFalse(GlobalRole.tutor.hasAtLeast(.dozent))
        XCTAssertTrue(GlobalRole.root.hasAtLeast(.user))
        XCTAssertFalse(GlobalRole.user.hasAtLeast(.root))
    }

    // MARK: - Codable

    func test_codableRoundtrip() throws {
        let original = self.makeProfile(given: "Max", family: "Mustermann")

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let data = try encoder.encode(original)
        let restored = try decoder.decode(UserProfile.self, from: data)

        XCTAssertEqual(restored, original)
    }

    // MARK: - Helpers

    private func makeProfile(
        given: String,
        family: String,
        formatted: String? = nil
    ) -> UserProfile {
        UserProfile(
            id: "x",
            orgId: "nord",
            username: "u",
            formattedName: formatted ?? "\(given) \(family)".trimmingCharacters(in: .whitespaces),
            givenName: given,
            familyName: family,
            namePrefix: nil,
            nameSuffix: nil,
            role: .autor,
            email: nil
        )
    }
}
