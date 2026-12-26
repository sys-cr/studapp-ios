//
//  JsonApiLecturerCommunicationRepository.swift
//  StudIpCore / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Live implementation of `LecturerCommunicationRepository` against
//  the Stud.IP 6.2 JSON:API. Analysis of the
//  Stud.IP 6.2 source (`lib/classes/JsonApi/Routes/News`,
//  `Routes/Messages`, `Routes/Courses/CoursesMembershipsIndex`)
//  established two clean endpoints; this repository wires both.
//
//  Announcement (course-bound news)
//  --------------------------------
//  `POST /courses/{courseId}/news`
//
//  Wire shape (validated by `AbstractNewsCreate::validateResourceDocument`
//  + `checkNewsDates`):
//      {
//        "data": {
//          "type": "news",
//          "attributes": {
//            "title": "<subject>",
//            "content": "<body>",
//            "comments-allowed": false,
//            "publication-start": "<ISO-8601>",  // REQUIRED (start < end)
//            "publication-end":   "<ISO-8601>"   // REQUIRED
//          }
//        }
//      }
//
//  NB: Stud.IP 6.2 requires BOTH date fields (`publication-start` and
//  `publication-end`); omitting one produces a 422 on create.
//
//  Authorization: server-side
//  `StudipNews::haveRangePermission('edit', courseId, userId)` –
//  resolves to the lecturer/tutor role for that course. The client
//  hides the affordance via `RoleResolver`; the server is the
//  authority on the actual permission.
//
//  Rundmail (mass message to all course members)
//  ---------------------------------------------
//  Stud.IP 6.2's dedicated `/mass-mails/*` endpoints are read-only
//  (and admin-only – `MassMailPermission::has`). The path for a
//  lecturer broadcast is two steps:
//
//    1. `GET /courses/{courseId}/memberships?page[limit]=…`
//       (paginated, follows the standard JSON:API page links).
//       Collect every membership's `userId` field – the resource
//       decoder already flattens the `relationships.user.data.id`
//       reference for us.
//
//    2. `POST /messages` with one document that lists ALL recipient
//       users in the `recipients` relationship:
//
//          {
//            "data": {
//              "type": "messages",
//              "attributes": {
//                "subject": "<subject>",
//                "message": "<body>"
//              },
//              "relationships": {
//                "recipients": {
//                  "data": [
//                    {"type": "users", "id": "<u1>"},
//                    {"type": "users", "id": "<u2>"},
//                    …
//                  ]
//                }
//              }
//            }
//          }
//
//    Stud.IP delivers the message to each recipient individually
//    (one row per recipient in the user-level inbox); we get one
//    server roundtrip per Rundmail, which keeps the rate-limit
//    surface tiny and matches the web-UI mass-mail
//    semantics.
//
//  Sender de-duplication
//  ---------------------
//  Stud.IP does not auto-strip the sender from a multi-recipient
//  post. The web UI tolerates this (the sender simply sees their
//  own message in the inbox). We mirror that behaviour rather than
//  fetch `/users/me` for every send – the marginal UX cost is
//  smaller than the round-trip cost, and the sender ID is not
//  trivially available in this layer without a session-repository
//  dependency.
//

import Foundation
#if canImport(OSLog)
    import OSLog
#endif

/// JSON:API-backed `LecturerCommunicationRepository`.
///
/// Construction follows the same closure-wrap pattern as
/// ``JsonApiUserSearchRepository`` so StudIpCore stays free of
/// any StudIpPlatform dependency.
public actor JsonApiLecturerCommunicationRepository: LecturerCommunicationRepository {
    let clientProvider: @Sendable (_ orgId: String) async throws -> JsonApiClient

    static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "lecturer.communication"
    )

    /// Page size for the memberships pull. Stud.IP caps page sizes
    /// per JSON:API config; 200 is a safe upper bound that minimises
    /// round-trips for the typical 20…200-member course while staying
    /// well below the server-side ceiling.
    private static let membershipPageSize = 200

    /// Default announcement visibility window when the lecturer sets no
    /// explicit expiry. Stud.IP 6.2 mandates a `publication-end`, so we
    /// supply one. 30 days mirrors a typical course-news lifetime.
    private static let defaultVisibilityDuration: TimeInterval = 30 * 24 * 60 * 60

    /// - Parameters:
    ///   - clientProvider: Returns an authenticated ``JsonApiClient`` per
    ///     `orgId` (closure-wrap so StudIpCore stays free of StudIpPlatform).
    public init(
        clientProvider: @escaping @Sendable (_ orgId: String) async throws -> JsonApiClient
    ) {
        self.clientProvider = clientProvider
    }

    // MARK: - Announcement

    /// Posts the trimmed announcement with a bounded visibility window.
    public func sendAnnouncement(
        _ input: LecturerAnnouncementInput
    ) async throws -> LecturerSendResult {
        let client = try await self.clientProvider(input.orgId)
        let trimmedTitle = input.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBody = input.body.trimmingCharacters(in: .whitespacesAndNewlines)

        // Stud.IP 6.2 `AbstractNewsCreate::checkNewsDates` REQUIRES **both**
        // `publication-start` and `publication-end` and enforces
        // `start < end` – they are NOT optional (a missing
        // `publication-start` is the 422 that made every announcement fail).
        // We publish immediately (start = now) and end at the lecturer's
        // chosen expiry, defaulting to now + 30 days when none is set or the
        // chosen date is not strictly after the start.
        let start = Date()
        let end: Date = if let chosen = input.expiresAt, chosen > start {
            chosen
        } else {
            start.addingTimeInterval(Self.defaultVisibilityDuration)
        }

        let attributes: [String: AnyJsonApiValue] = [
            "title": .string(trimmedTitle),
            "content": .string(trimmedBody),
            "comments-allowed": .boolean(false),
            "publication-start": .string(Self.iso8601(start)),
            "publication-end": .string(Self.iso8601(end))
        ]

        let body = JsonApiWriteBody(type: "news", attributes: attributes)
        let path = "courses/\(input.courseId)/news"

        do {
            let doc = try await client.post(
                AnnouncementResource.self,
                body: body,
                at: path
            )
            let createdId = Self.firstResourceId(in: doc)
            Self.logger.info(
                "announcement created in course \(input.courseId, privacy: .private(mask: .hash))"
            )
            return LecturerSendResult(recipientCount: 1, createdResourceId: createdId)
        } catch let error as JsonApiError {
            // Surface the REAL server rejection so a failure is diagnosable
            // instead of being collapsed into a misleading "check your
            // connection" message downstream. Status / code / source-pointers
            // are safe to log publicly; `title` / `detail` are free-text the
            // server may echo submitted input into, so they stay `.private`
            // (data minimisation).
            Self.logger.error(
                """
                announcement POST \(path, privacy: .private(mask: .hash)) rejected – \
                status=\(error.status, privacy: .public) \
                code=\(error.code ?? "–", privacy: .public) \
                source=\(error.source.map { "\($0)" } ?? "–", privacy: .public) \
                title=\(error.title ?? "–", privacy: .private) \
                detail=\(error.detail ?? "–", privacy: .private)
                """
            )
            throw Self.mapError(error, totalRecipients: nil)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Non-JSON:API error (e.g. response-decode failure on a 201, or
            // a transport error). It would otherwise surface past the caller's
            // `JsonApiError` catch as a generic "network" message; log the
            // concrete type so the real cause is visible.
            Self.logger.error(
                """
                announcement POST \(path, privacy: .private(mask: .hash)) failed with non-JsonApiError \
                type=\(String(describing: type(of: error)), privacy: .public) \
                desc=\(error.localizedDescription, privacy: .private)
                """
            )
            throw LecturerCommunicationError.network(
                underlyingDescription: String(describing: type(of: error))
            )
        }
    }

    // MARK: - Mass mail

    /// Collects all participant IDs, then sends one message to all of them.
    public func sendMassMail(
        _ input: LecturerMassMailInput
    ) async throws -> LecturerSendResult {
        let client = try await self.clientProvider(input.orgId)

        // Step 1: collect every membership's user-id via the paginated
        // memberships endpoint. We dedupe on insert because Stud.IP can
        // legally return the same user as both `dozent` and `tutor` of
        // the same course (mixed-role edge case in some seminars).
        let recipients = try await self.collectRecipients(
            client: client,
            courseId: input.courseId
        )

        guard recipients.isEmpty == false else {
            // Course has no members – surface as `partialFailure(0, 0)`
            // so the composer can render "noone reached" instead of a
            // generic network error.
            throw LecturerCommunicationError.partialFailure(delivered: 0, total: 0)
        }

        // Step 2: one POST that addresses every collected user-id in
        // the recipients relationship.
        let trimmedSubject = input.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBody = input.body.trimmingCharacters(in: .whitespacesAndNewlines)
        let sortedRecipients = recipients.sorted()
        let body = JsonApiWriteBody(
            type: "messages",
            attributes: [
                "subject": .string(trimmedSubject),
                "message": .string(trimmedBody)
            ],
            relationships: [
                "recipients": .toMany(
                    sortedRecipients.map { (type: "users", id: $0) }
                )
            ]
        )

        do {
            let doc = try await client.post(
                MessageResource.self,
                body: body,
                at: "messages"
            )
            let createdId = Self.firstResourceId(in: doc)
            Self.logger.info(
                "mass-mail sent: course=\(input.courseId, privacy: .private(mask: .hash)) recipients=\(recipients.count, privacy: .public)"
            )
            return LecturerSendResult(
                recipientCount: recipients.count,
                createdResourceId: createdId
            )
        } catch let error as JsonApiError {
            throw Self.mapError(error, totalRecipients: recipients.count)
        }
    }

    // MARK: - Helpers

    /// Loads the course's participants, excluding lecturers and tutors, in one
    /// paged sweep. All or an error: the list is exported as a file, where
    /// nobody could see that people are missing.
    public func courseMembers(courseId: String, orgId: String) async throws -> [CourseMember] {
        let client = try await self.clientProvider(orgId)
        var members: [CourseMember] = []
        var seen: Set<String> = []
        do {
            // `?include=user` pulls each member's user resource alongside the
            // membership in one paged sweep. The membership's own
            // `attributes.label` is a rarely-set free-text field (empty on
            // most instances), so the display name comes from the included
            // user's `formatted-name`.
            let (resources, included) = try await client.fetchAllPages(
                CourseMembershipResource.self,
                at: "courses/\(courseId)/memberships",
                filters: [:],
                includes: ["user"],
                pageSize: Self.membershipPageSize
            )
            let nameByUserId = Self.userNameIndex(from: included)
            let emailByUserId = Self.userEmailIndex(from: included)

            for resource in resources {
                if Task.isCancelled { throw CancellationError() }
                // Teaching staff (`dozent` + `tutor`) are shown in their own
                // "Lehrende" card above the roster – exclude them here so they
                // aren't listed twice. Authors/students stay (no separate card).
                guard resource.permission != "dozent",
                      resource.permission != "tutor" else { continue }
                let memberId = resource.userId ?? resource.id
                guard seen.insert(memberId).inserted else { continue }
                members.append(
                    CourseMember(
                        id: memberId,
                        name: Self.resolveName(resource: resource, nameByUserId: nameByUserId, fallback: memberId),
                        permission: resource.permission,
                        email: resource.userId.flatMap { emailByUserId[$0] }
                    )
                )
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as JsonApiError {
            throw Self.mapError(error, totalRecipients: members.count)
        }
        return members.sorted {
            $0.roleRank != $1.roleRank
                ? $0.roleRank < $1.roleRank
                : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private func collectRecipients(
        client: JsonApiClient,
        courseId: String
    ) async throws -> Set<String> {
        let stream = client.paginate(
            CourseMembershipResource.self,
            at: "courses/\(courseId)/memberships",
            filters: [:],
            pageSize: Self.membershipPageSize
        )
        var ids: Set<String> = []
        do {
            for try await resource in stream {
                if Task.isCancelled { throw CancellationError() }
                if let uid = resource.userId, uid.isEmpty == false {
                    ids.insert(uid)
                }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as JsonApiError {
            throw Self.mapError(error, totalRecipients: ids.count)
        }
        return ids
    }

    /// Builds `userId → display name` from the included `users` resources.
    /// Prefers `formatted-name`; falls back to `given-name family-name`.
    static func userNameIndex(from included: [AnyJsonApiResource]) -> [String: String] {
        var index: [String: String] = [:]
        for resource in included where resource.type == "users" {
            let formatted = Self.stringAttribute(resource, "formatted-name")
            if let formatted, formatted.isEmpty == false {
                index[resource.id] = formatted
                continue
            }
            let given = Self.stringAttribute(resource, "given-name") ?? ""
            let family = Self.stringAttribute(resource, "family-name") ?? ""
            let combined = "\(given) \(family)".trimmingCharacters(in: .whitespaces)
            if combined.isEmpty == false {
                index[resource.id] = combined
            }
        }
        return index
    }

    /// Builds `userId → visible e-mail` from the included `users`
    /// resources. Empty / missing e-mails are omitted.
    private static func userEmailIndex(from included: [AnyJsonApiResource]) -> [String: String] {
        var index: [String: String] = [:]
        for resource in included where resource.type == "users" {
            if let email = Self.stringAttribute(resource, "email"), email.isEmpty == false {
                index[resource.id] = email
            }
        }
        return index
    }

    /// Resolves the best available display name: included user's name →
    /// membership `label` → `fallback` (the opaque id, last resort).
    static func resolveName(
        resource: CourseMembershipResource,
        nameByUserId: [String: String],
        fallback: String
    ) -> String {
        if let uid = resource.userId, let name = nameByUserId[uid], name.isEmpty == false {
            return name
        }
        let label = resource.label.trimmingCharacters(in: .whitespacesAndNewlines)
        return label.isEmpty ? fallback : label
    }

    private static func stringAttribute(_ resource: AnyJsonApiResource, _ key: String) -> String? {
        if case let .string(value) = resource.rawAttributes[key] {
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    private static func iso8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    private static func firstResourceId(
        in doc: JsonApiDocument<some JsonApiResource>
    ) -> String? {
        switch doc.data {
        case let .single(resource):
            resource.id
        case let .collection(resources):
            resources.first?.id
        }
    }

    /// Maps JSON:API errors to the protocol-level
    /// `LecturerCommunicationError` cases the composer view-model
    /// already knows how to translate.
    private static func mapError(
        _ error: JsonApiError,
        totalRecipients: Int?
    ) -> LecturerCommunicationError {
        switch error.status {
        case 401, 403:
            return .notALecturer
        case 429:
            return .rateLimited
        case let status where (500 ... 599).contains(status):
            if let total = totalRecipients {
                return .partialFailure(delivered: 0, total: total)
            }
            return .network(underlyingDescription: "HTTP \(status)")
        default:
            return .network(
                underlyingDescription: error.title ?? "HTTP \(error.status)"
            )
        }
    }
}
