//
//  JsonApiLecturerCommunicationRepository+AnnouncementEditing.swift
//  StudIpCore / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Editing and deleting a course announcement against the Stud.IP 6.2
//  JSON:API (`lib/classes/JsonApi/Routes/News`):
//
//    GET    /news/{id}   NewsShow    – `havePermission('view')`
//    PATCH  /news/{id}   NewsUpdate  – `havePermission('edit')`
//    DELETE /news/{id}   NewsDelete  – `havePermission('delete')`
//
//  `StudipNews::havePermission` grants both to root, to the author (and
//  their deputy), and otherwise by range: `edit` needs tutor or lecturer
//  rights in *one* of the announcement's courses, `delete` in *all* of
//  them. The app offers the actions to a course's tutors and lecturers;
//  the server's answer stays authoritative (403 → `.notALecturer`).
//
//  Logging: status, code and the hashed path only – never title or
//  content, and never the server's free-text error detail in clear.
//

import Foundation
#if canImport(OSLog)
    import OSLog
#endif

public extension JsonApiLecturerCommunicationRepository {
    /// Fetches the stored announcement with its raw content and dates.
    func announcementForEditing(id: String, orgId: String) async throws -> EditableAnnouncement {
        let client = try await self.clientProvider(orgId)
        let path = "news/\(id)"
        do {
            let doc = try await client.fetch(NewsEditResource.self, at: path)
            guard case let .single(resource) = doc.data else {
                throw LecturerCommunicationError.notFound
            }
            return EditableAnnouncement(
                id: resource.id,
                title: resource.title,
                content: resource.content,
                publicationStart: resource.publicationStart,
                publicationEnd: resource.publicationEnd
            )
        } catch {
            throw Self.editFailure(error, operation: "GET", path: path)
        }
    }

    /// Sends the sparse PATCH and returns the stored result.
    func updateAnnouncement(_ update: LecturerAnnouncementUpdate) async throws -> AnnouncementResource {
        let client = try await self.clientProvider(update.orgId)
        let path = "news/\(update.original.id)"
        do {
            let doc = try await client.patch(
                AnnouncementResource.self,
                id: update.original.id,
                type: AnnouncementResource.type,
                fields: update.attributes,
                at: path
            )
            guard case let .single(resource) = doc.data else {
                throw LecturerCommunicationError.network(underlyingDescription: "empty PATCH answer")
            }
            Self.logger.info("announcement updated in course \(update.courseId, privacy: .private(mask: .hash))")
            return resource
        } catch {
            throw Self.editFailure(error, operation: "PATCH", path: path)
        }
    }

    /// Deletes the announcement on the server.
    func deleteAnnouncement(id: String, orgId: String) async throws {
        let client = try await self.clientProvider(orgId)
        let path = "news/\(id)"
        do {
            try await client.delete(at: path)
            Self.logger.info("announcement deleted")
        } catch {
            throw Self.editFailure(error, operation: "DELETE", path: path)
        }
    }

    /// Maps a failed edit request to the composer's error vocabulary.
    internal static func editFailure(_ error: any Error, operation: String, path: String) -> any Error {
        switch error {
        case is CancellationError, is LecturerCommunicationError:
            return error
        case let error as JsonApiError:
            Self.logger.error(
                """
                announcement \(operation, privacy: .public) \(path, privacy: .private(mask: .hash)) rejected – \
                status=\(error.status, privacy: .public) code=\(error.code ?? "–", privacy: .public) \
                detail=\(error.detail ?? "–", privacy: .private)
                """
            )
            return Self.editError(status: error.status, title: error.title)
        default:
            logger.error(
                """
                announcement \(operation, privacy: .public) failed – \
                type=\(String(describing: type(of: error)), privacy: .public)
                """
            )
            return LecturerCommunicationError.network(underlyingDescription: String(describing: type(of: error)))
        }
    }

    /// Status → error for the edit and delete routes.
    internal static func editError(status: Int, title: String?) -> LecturerCommunicationError {
        switch status {
        case 401, 403: .notALecturer
        case 404, 410: .notFound
        case 400, 422: .invalidInput
        case 429: .rateLimited
        default: .network(underlyingDescription: title ?? "HTTP \(status)")
        }
    }
}

/// `news` resource with the publication dates kept as the server wrote
/// them – re-sent verbatim on PATCH, so no round trip through `Date`.
struct NewsEditResource: JsonApiResource {
    static let type = "news"

    let id: String
    let title: String
    let content: String
    let publicationStart: String
    let publicationEnd: String

    enum CodingKeys: String, CodingKey {
        case id, title, content
        case publicationStart = "publication-start"
        case publicationEnd = "publication-end"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.content = try container.decodeIfPresent(String.self, forKey: .content) ?? ""
        self.publicationStart = try container.decode(String.self, forKey: .publicationStart)
        self.publicationEnd = try container.decode(String.self, forKey: .publicationEnd)
    }
}
