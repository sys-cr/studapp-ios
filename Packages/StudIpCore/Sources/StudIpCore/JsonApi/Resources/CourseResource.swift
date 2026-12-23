//
// CourseResource.swift
// StudIpCore / JsonApi / Resources
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// JSON:API type `courses`, incoming representation.
//
// Source: `GET /users/{id}/courses?filter[semester]={id}` (see
// `JsonApi/Routes/Courses/CoursesByUserIndex.php`). Auth-required.
//
// Decoded by the JsonApiClient and immediately converted into the
// domain via Course/from(resource:orgId:semesterId:colorGroup:).
// The `description` body is routed through HtmlBodySanitizer
// (defense-in-depth, same rule as Announcement/Event).
//

import Foundation

/// Incoming JSON:API resource for Stud.IP courses (`type = "courses"`).
///
/// Stud.IP's schema (`JsonApi/Schemas/Course.php`) emits **kebab-case**
/// for multi-part attribute names (`course-number`, `course-type`); we
/// map them onto camelCase properties through explicit CodingKeys.
public struct CourseResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "courses"

    /// Stud.IP course ID.
    public let id: String

    /// Stud.IP `attributes.title` – display name, e.g. "Discrete Mathematics I".
    public let title: String

    /// Stud.IP `attributes.subtitle` – optional subtitle line, e.g.
    /// "Methods and tools". Stud.IP converts empty strings to `null`
    /// server-side.
    public let subtitle: String?

    /// Stud.IP `attributes.course-number` – institution course number,
    /// e.g. "INF26.042". Optional.
    public let courseNumber: String?

    /// Stud.IP `attributes.course-type` – internal `seminar.status` code
    /// (1=lecture, 2=seminar, 3=tutorial, 4=lab, 5=colloquium, …).
    /// Mapping see the `sem_types` table. We forward the raw value;
    /// the domain mapping happens in Course.
    public let courseType: Int

    /// Stud.IP `attributes.description` – **raw** description text. Some
    /// Stud.IP modules store HTML there; always route through
    /// HtmlBodySanitizer. Optional.
    public let description: String?

    /// Stud.IP `attributes.location` – location / room (often the
    /// default room from `seminare.ort`). Optional.
    public let location: String?

    /// Stud.IP `attributes.miscellaneous` – "Misc" free-text field
    /// (often HTML), optional. We do not adopt it into domain Course –
    /// exposed only for capability detection.
    public let miscellaneous: String?

    /// Stud.IP `relationships.start-semester.data.id` – foreign key to
    /// the course's start semester. Surfaced by the JsonApiClient from
    /// the `relationships` block during decoding; `nil` if the course
    /// belongs to no semester (e.g. permanent study groups).
    public let startSemesterId: String?

    /// Stud.IP `relationships.sem-class.data.id` – the course's category
    /// (`sem_classes`). Only present when the request asks for
    /// `include=sem-class`; `nil` otherwise.
    public let semClassId: String?

    /// Default avatar URL from `meta.avatar.small`. Stud.IP renders study
    /// groups with their own default avatar, which is the only
    /// study-group signal the API carries besides the class ID.
    public let avatarSmallUrl: String?

    /// The picture the course set in Stud.IP, from `meta.avatar` (medium
    /// first, as for people). `nil` for the default pictures Stud.IP serves
    /// for courses and study groups without one.
    public let avatarURL: URL?

    /// Whether the course is a Stud.IP study group.
    ///
    /// The JSON:API does not expose `sem_classes.studygroup_mode`. A
    /// standard installation creates the single study-group class with
    /// ID 99; the study-group default avatar covers groups without a
    /// custom picture on installations that deviate from that.
    public var isStudyGroup: Bool {
        if self.semClassId == Self.studyGroupSemClassId { return true }
        return self.avatarSmallUrl?.contains(Self.studyGroupAvatarMarker) == true
    }

    /// Stud.IP's default study-group class (`sem_classes.id`).
    static let studyGroupSemClassId = "99"

    /// Path fragment of the default picture of a study group.
    private static let studyGroupAvatarMarker = "/avatars/course/studygroup_"

    /// Path fragment of the default picture of a course.
    private static let courseAvatarMarker = "/avatars/course/nobody_"

    /// Creates a course resource from decoded values.
    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        courseNumber: String? = nil,
        courseType: Int = 0,
        description: String? = nil,
        location: String? = nil,
        miscellaneous: String? = nil,
        startSemesterId: String? = nil,
        semClassId: String? = nil,
        avatarSmallUrl: String? = nil,
        avatarURL: URL? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.courseNumber = courseNumber
        self.courseType = courseType
        self.description = description
        self.location = location
        self.miscellaneous = miscellaneous
        self.startSemesterId = startSemesterId
        self.semClassId = semClassId
        self.avatarSmallUrl = avatarSmallUrl
        self.avatarURL = avatarURL
    }

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case subtitle
        case courseNumber = "course-number"
        case courseType = "course-type"
        case description
        case location
        case miscellaneous
        case startSemesterId = "start-semester-id"
        case semClassId = "sem-class-id"
        case avatar = "meta-avatar"
    }

    /// The sizes of `meta.avatar`. They stand next to `customized` (a bool);
    /// a malformed entry only costs that size.
    private struct Avatar: Decodable {
        let small: String?
        let medium: String?
        let normal: String?

        enum CodingKeys: String, CodingKey {
            case small, medium, normal
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.small = try? c.decodeIfPresent(String.self, forKey: .small)
            self.medium = try? c.decodeIfPresent(String.self, forKey: .medium)
            self.normal = try? c.decodeIfPresent(String.self, forKey: .normal)
        }

        /// The address of the course's own picture, `nil` for a default one.
        var customURL: URL? {
            let address = [self.medium, self.normal, self.small]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { $0.isEmpty == false }
            guard let address,
                  address.contains(CourseResource.courseAvatarMarker) == false,
                  address.contains(CourseResource.studyGroupAvatarMarker) == false
            else { return nil }
            return URL(string: address)
        }
    }

    /// Decodes the course. Study groups carry `"course-type": null`; that
    /// maps to `0` (unknown) instead of failing the whole course list.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.title = try c.decode(String.self, forKey: .title)
        self.subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle)
        self.courseNumber = try c.decodeIfPresent(String.self, forKey: .courseNumber)
        self.courseType = try c.decodeIfPresent(Int.self, forKey: .courseType) ?? 0
        self.description = try c.decodeIfPresent(String.self, forKey: .description)
        self.location = try c.decodeIfPresent(String.self, forKey: .location)
        self.miscellaneous = try c.decodeIfPresent(String.self, forKey: .miscellaneous)
        self.startSemesterId = try c.decodeIfPresent(String.self, forKey: .startSemesterId)
        self.semClassId = try c.decodeIfPresent(String.self, forKey: .semClassId)
        let avatar = try? c.decodeIfPresent(Avatar.self, forKey: .avatar)
        self.avatarSmallUrl = avatar?.small
        self.avatarURL = avatar?.customURL
    }
}
