//
//  JsonApiTypes.swift
//  StudIpCore (JsonApi sub-module)
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Pure data types used by ``JsonApiClient``:
//    - Envelope (`JsonApiDocument`, `JsonApiLinks`, `AnyJsonApiValue`)
//    - Write-body types (`JsonApiWriteBody`, `MultipartUpload`,
//      `JsonApiRelationship`)
//    - Resource protocol + type-erased resource
//    - `JsonApiError`
//
//  Behaviour-free, no networking – this file is safe to import without
//  pulling the actor itself, e.g. from tests that only need to
//  construct fixture documents.
//

import Foundation

// MARK: - JSON:API Envelope

/// JSON:API document with a primary resource (single or collection).
public struct JsonApiDocument<Primary: JsonApiResource>: Sendable {
    /// Primary data of the document: one resource or a collection.
    public enum Payload: Sendable {
        case single(Primary)
        case collection([Primary])
    }

    /// Primary data decoded from the top-level `data` member.
    public let data: Payload
    /// Resources from the top-level `included` member, kept type-erased.
    public let included: [AnyJsonApiResource]
    /// Top-level `links` object, if present.
    public let links: JsonApiLinks?
    /// Top-level `meta` object, if present.
    public let meta: [String: AnyJsonApiValue]?

    /// Creates a document from already decoded parts.
    public init(
        data: Payload,
        included: [AnyJsonApiResource] = [],
        links: JsonApiLinks? = nil,
        meta: [String: AnyJsonApiValue]? = nil
    ) {
        self.data = data
        self.included = included
        self.links = links
        self.meta = meta
    }

    /// Number of entries of the whole paginated collection
    /// (`meta.page.total`), when the server reports it.
    public var pageTotal: Int? {
        guard case let .object(page)? = self.meta?["page"],
              case let .integer(total)? = page["total"] else { return nil }
        return total
    }
}

/// The `links` object of a JSON:API document: the canonical link to the
/// resource itself plus the pagination cursors a collection carries.
public struct JsonApiLinks: Codable, Sendable {
    /// Canonical link to the resource or collection (`links.self`).
    public let selfLink: String?
    /// Link to the first page of a collection.
    public let first: String?
    /// Link to the next page; `nil` on the last page.
    public let next: String?
    /// Link to the last page of a collection.
    public let last: String?
    /// Link to the previous page; `nil` on the first page.
    public let prev: String?

    /// Creates a links object; every link defaults to `nil`.
    public init(
        selfLink: String? = nil,
        first: String? = nil,
        next: String? = nil,
        last: String? = nil,
        prev: String? = nil
    ) {
        self.selfLink = selfLink
        self.first = first
        self.next = next
        self.last = last
        self.prev = prev
    }

    enum CodingKeys: String, CodingKey {
        case selfLink = "self"
        case first, next, last, prev
    }
}

/// Type-erased JSON value (for meta fields whose structure is not known
/// statically, and for the write paths in `JsonApiWriteBody.attributes`).
public enum AnyJsonApiValue: Sendable {
    case string(String)
    case integer(Int)
    case double(Double)
    case boolean(Bool)
    case null
    case array([AnyJsonApiValue])
    case object([String: AnyJsonApiValue])

    /// Converts to a `JSONSerialization`-compatible representation
    /// (`String` / `Int` / `Double` / `Bool` / `NSNull` / `[Any]` / `[String: Any]`).
    /// Used internally when building the write body.
    var jsonObject: Any {
        switch self {
        case let .string(value): value
        case let .integer(value): value
        case let .double(value): value
        case let .boolean(value): value
        case .null: NSNull()
        case let .array(items): items.map(\.jsonObject)
        case let .object(dict): dict.mapValues { $0.jsonObject }
        }
    }
}

// MARK: - Write-body types

/// Relationship in a JSON:API write body.
///
/// Used in ``JsonApiWriteBody/relationships`` – e.g. for `recipients`
/// on `POST /messages` (multi-user reference).
public enum JsonApiRelationship: Sendable {
    /// `{ "data": { "type": "...", "id": "..." } }`
    case toOne(type: String, id: String)
    /// `{ "data": [ { "type": "...", "id": "..." }, … ] }`
    case toMany([(type: String, id: String)])
    /// `{ "data": null }` – explicit unlinking of a relationship.
    case null

    var jsonObject: [String: Any] {
        switch self {
        case let .toOne(type, id):
            ["data": ["type": type, "id": id]]
        case let .toMany(pairs):
            ["data": pairs.map { ["type": $0.type, "id": $0.id] }]
        case .null:
            ["data": NSNull()]
        }
    }
}

/// JSON:API write body for `post(_:body:at:)`.
///
/// Wire form:
/// ```json
/// { "data": { "type": "<type>", "attributes": { … }, "relationships": { … } } }
/// ```
///
/// Sparse PATCH updates are built via the separate
/// ``JsonApiClient/patch(_:id:type:fields:at:)`` – the caller supplies the
/// `fields` dictionary directly (no redundant body type).
public struct JsonApiWriteBody: Sendable {
    /// JSON:API resource type of the written resource.
    public let type: String
    /// Attributes to send in the request body.
    public let attributes: [String: AnyJsonApiValue]
    /// Relationships to send in the request body.
    public let relationships: [String: JsonApiRelationship]

    /// Creates a write body with optional attributes and relationships.
    public init(
        type: String,
        attributes: [String: AnyJsonApiValue] = [:],
        relationships: [String: JsonApiRelationship] = [:]
    ) {
        self.type = type
        self.attributes = attributes
        self.relationships = relationships
    }
}

/// Multipart upload payload for ``JsonApiClient/upload(_:multipart:at:)``.
///
/// Stud.IP convention for `POST /folders/{id}/file-refs`:
/// - Multipart part name `"file"`
/// - `Slug` header carries the (URL-encoded) custom filename
/// - Server returns the created `file-refs` resource.
///
/// Caller responsibility: `filename` has already passed through
/// ``PathSanitizer`` / the MIME allowlist. The client only rejects
/// CRLF injection in the slug header.
public struct MultipartUpload: Sendable {
    /// Raw bytes of the file to upload.
    public let fileData: Data
    /// MIME type sent for the file part.
    public let mimeType: String
    /// File name sent for the file part.
    public let filename: String

    /// Creates an upload payload from file bytes, MIME type and file name.
    public init(fileData: Data, mimeType: String, filename: String) {
        self.fileData = fileData
        self.mimeType = mimeType
        self.filename = filename
    }
}

// MARK: - Resource protocol

/// Implemented by every concrete resource (Course, User, Semester…).
public protocol JsonApiResource: Decodable, Sendable, Identifiable where ID == String {
    /// JSON:API type, e.g. `"courses"`, `"users"`.
    static var type: String { get }

    /// Unique ID within the type.
    var id: String { get }
}

/// Type-erased resource for the include resolver.
public struct AnyJsonApiResource: Sendable {
    /// JSON:API resource type.
    public let type: String
    /// JSON:API resource ID.
    public let id: String
    /// Undecoded `attributes` object.
    public let rawAttributes: [String: AnyJsonApiValue]
    /// Undecoded `relationships` object, if present.
    public let rawRelationships: [String: AnyJsonApiValue]?
    /// Undecoded resource-level `meta` object, if present (Stud.IP puts
    /// the avatar URLs of `users` there).
    public let rawMeta: [String: AnyJsonApiValue]?

    /// Creates a type-erased resource from its raw members.
    public init(
        type: String,
        id: String,
        rawAttributes: [String: AnyJsonApiValue],
        rawRelationships: [String: AnyJsonApiValue]? = nil,
        rawMeta: [String: AnyJsonApiValue]? = nil
    ) {
        self.type = type
        self.id = id
        self.rawAttributes = rawAttributes
        self.rawRelationships = rawRelationships
        self.rawMeta = rawMeta
    }
}

// MARK: - Error type

/// A refusal from the JSON:API server, carried as a Swift error.
///
/// Keeps the HTTP status next to the server's own error object so a
/// caller can tell a transport failure from a well-formed rejection and
/// react to the specific `code` rather than to the status alone.
public struct JsonApiError: Error, Sendable, Equatable, LocalizedError, CustomStringConvertible,
    CustomDebugStringConvertible {
    /// HTTP status code of the failed response.
    public let status: Int
    /// Application-specific error code from the error object, if any.
    public let code: String?
    /// Short human-readable summary from the error object, if any.
    public let title: String?
    /// Detailed human-readable explanation from the error object, if any.
    public let detail: String?
    /// `source` object pointing at the offending part of the request, if any.
    public let source: [String: String]?
    /// Server-requested wait before retrying, from the `Retry-After`
    /// header of a 429/503 response. `nil` when the header was absent.
    public let retryAfter: TimeInterval?
    /// The app-connect error reference (`errors[0].id`, 10 hex characters):
    /// the random token the plugin also wrote to its error log, so a reported
    /// problem can be found there again. `nil` for a correct rejection, a core
    /// error, or any answer that carries no such id. Anonymous and random, so
    /// safe to log and to show.
    public let reference: String?

    /// ``code`` of a request that never reached a server.
    static let notSentCode = "not_sent"

    /// ``code`` of a request that got no answer.
    static let transportCode = "transport"

    /// Whether the server could not be reached or did not answer.
    var isConnectionFailure: Bool {
        self.code == Self.notSentCode || self.code == Self.transportCode
    }

    /// Whether the server certainly did not carry the request out: it was
    /// never sent, or refused. After a timeout, a dropped connection or a
    /// server error nobody knows.
    var provesNothingHappened: Bool {
        self.code == Self.notSentCode || ((400 ..< 500).contains(self.status) && self.status != 408)
    }

    /// Creates an error for the given status and optional error-object fields.
    public init(
        status: Int,
        code: String? = nil,
        title: String? = nil,
        detail: String? = nil,
        source: [String: String]? = nil,
        retryAfter: TimeInterval? = nil,
        reference: String? = nil
    ) {
        self.status = status
        self.code = code
        self.title = title
        self.detail = detail
        self.source = source
        self.retryAfter = retryAfter
        self.reference = reference
    }

    /// Concatenates the non-empty fields into a diagnostic-friendly string.
    /// Used by the standard `Error.localizedDescription` and by the logger –
    /// without this conformance Swift falls back to the NSError bridge
    /// (`"… error 1."`), which swallows every field.
    public var errorDescription: String? {
        self.description
    }

    /// Safe default representation. Deliberately omits the free-text
    /// `title` / `detail` values: Stud.IP can echo submitted input back in
    /// those (e.g. a 422 quoting a message subject or recipient), so they
    /// must never end up in a `privacy: .public` log via this string
    /// (data minimisation). Only the status, machine `code` and the JSON:API
    /// `source` field-pointers (schema paths, not user data) are included.
    /// For full server text when debugging, use ``debugDescription`` and log
    /// it `privacy: .private`.
    public var description: String {
        var parts: [String] = []
        if self.status >= 0 { parts.append("status=\(self.status)") }
        if let code, code.isNotEmpty { parts.append("code=\(code)") }
        if let title, title.isNotEmpty { parts.append("hasTitle=true") }
        if let detail, detail.isNotEmpty { parts.append("hasDetail=true") }
        if let source, source.isNotEmpty {
            let pairs = source.sorted(by: { $0.key < $1.key })
                .map { "\($0.key)=\($0.value)" }
                .joined(separator: ",")
            parts.append("source={\(pairs)}")
        }
        // `Int(_:)` traps above `Int.max`; the value is only printed, so an
        // out-of-range one is printed as such instead of taking the app down.
        if let retryAfter { parts.append("retryAfter=\(Int(exactly: retryAfter.rounded()).map(String.init) ?? "∞")") }
        // The reference is a random, anonymous token – safe in a public log,
        // and the one thing that ties this error to the operator's log row.
        if let reference, reference.isNotEmpty { parts.append("ref=\(reference)") }
        return "JsonApiError(\(parts.joined(separator: " ")))"
    }

    /// Verbose form **including** the server-supplied `title` / `detail`
    /// text. These may contain echoed user input – only ever log this
    /// `privacy: .private`, never `.public`.
    public var debugDescription: String {
        var parts: [String] = [self.description]
        if let title, title.isNotEmpty { parts.append("title=\(title)") }
        if let detail, detail.isNotEmpty { parts.append("detail=\(detail)") }
        return parts.joined(separator: " ")
    }
}
