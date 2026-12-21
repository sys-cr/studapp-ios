//
//  UserMeResource.swift
//  StudIpCore / JsonApi / Resources
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  JSON:API resource for `GET /users/me` plus profile fields.
//

import Foundation

/// JSON:API resource for `GET /users/me` – returns the Stud.IP database
/// ID and profile fields of the currently signed-in user.
///
/// **Wire format:** Stud.IP emits **kebab-case** for multi-part
/// attribute names (`formatted-name`, `given-name`, …), matching the
/// JSON:API convention and the same pattern as `CourseResource`. We map
/// those to camelCase Swift properties via explicit `CodingKeys`.
///
/// **Tolerance:** all profile fields fall back to `""` when the server
/// omits them or sends `null` (privacy filtering, partial profiles, …).
/// Only `id` is required – without it the response is meaningless.
public struct UserMeResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "users"

    /// Stud.IP user ID.
    public let id: String
    /// Login name; empty when not exposed.
    public let username: String
    /// Server-formatted full name; empty when not exposed.
    public let formattedName: String
    /// Given name; empty when not exposed.
    public let givenName: String
    /// Family name; empty when not exposed.
    public let familyName: String
    /// Name prefix such as an academic title; empty when not exposed.
    public let namePrefix: String
    /// Name suffix; empty when not exposed.
    public let nameSuffix: String
    /// Stud.IP global permission, e.g. `autor` or `dozent`; empty when not exposed.
    public let permission: String
    /// E-mail address; empty when not exposed.
    public let email: String
    /// Stud.IP profile language preference (gettext-style locale –
    /// `de_DE`, `en_GB`, `fr_FR`, …). Server-side **conditional**:
    /// only emitted when the requesting user has edit-permission on
    /// the target user; for `/users/me` that is always true. Empty
    /// string means "not exposed by this server / endpoint".
    public let preferredLanguage: String
    /// Profile picture (`meta.avatar`, medium size), `nil` when not delivered.
    public let avatarURL: URL?

    /// Creates a user resource; profile fields default to empty strings.
    public init(
        id: String,
        username: String = "",
        formattedName: String = "",
        givenName: String = "",
        familyName: String = "",
        namePrefix: String = "",
        nameSuffix: String = "",
        permission: String = "",
        email: String = "",
        preferredLanguage: String = "",
        avatarURL: URL? = nil
    ) {
        self.id = id
        self.username = username
        self.formattedName = formattedName
        self.givenName = givenName
        self.familyName = familyName
        self.namePrefix = namePrefix
        self.nameSuffix = nameSuffix
        self.permission = permission
        self.email = email
        self.preferredLanguage = preferredLanguage
        self.avatarURL = avatarURL
    }

    enum CodingKeys: String, CodingKey {
        case id
        case username
        case formattedName = "formatted-name"
        case givenName = "given-name"
        case familyName = "family-name"
        case namePrefix = "name-prefix"
        case nameSuffix = "name-suffix"
        case permission
        case email
        case preferredLanguage = "preferred-language"
        case avatar = "meta-avatar"
    }

    /// Decodes the resource, requiring only `id` and tolerating missing or `null` fields.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // `id` is the only required field – without it the whole
        // resource is unusable and we want a hard error.
        self.id = try container.decode(String.self, forKey: .id)
        // Profile fields: tolerate omission AND `null` (Stud.IP varies
        // by profile-visibility setting). Defaults match the manual
        // init so callers see the same empty-string semantics either way.
        self.username = try container.decodeIfPresent(String.self, forKey: .username) ?? ""
        self.formattedName = try container.decodeIfPresent(String.self, forKey: .formattedName) ?? ""
        self.givenName = try container.decodeIfPresent(String.self, forKey: .givenName) ?? ""
        self.familyName = try container.decodeIfPresent(String.self, forKey: .familyName) ?? ""
        self.namePrefix = try container.decodeIfPresent(String.self, forKey: .namePrefix) ?? ""
        self.nameSuffix = try container.decodeIfPresent(String.self, forKey: .nameSuffix) ?? ""
        self.permission = try container.decodeIfPresent(String.self, forKey: .permission) ?? ""
        self.email = try container.decodeIfPresent(String.self, forKey: .email) ?? ""
        // `preferred-language` is server-conditional (only when the
        // requesting user can edit the target user). For `/users/me`
        // that should always be true, but we tolerate omission anyway.
        self.preferredLanguage = try container.decodeIfPresent(String.self, forKey: .preferredLanguage) ?? ""
        // `meta.avatar` maps sizes to URLs next to `customized` (a bool), so
        // only the sizes are read; a malformed entry only costs the picture.
        let avatar = try? container.decodeIfPresent(Avatar.self, forKey: .avatar)
        self.avatarURL = (avatar?.medium ?? avatar?.small).flatMap(URL.init(string:))
    }

    private struct Avatar: Decodable {
        let small: String?
        let medium: String?
    }
}
