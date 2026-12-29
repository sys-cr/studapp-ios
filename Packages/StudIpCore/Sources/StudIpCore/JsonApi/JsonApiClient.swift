//
//  JsonApiClient.swift
//  StudIpCore (JsonApi sub-module)
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Actor-isolated JSON:API v1.1 client. The data types it uses
//  (envelope, write-body, error, resource protocol) live in
//  ``JsonApiTypes.swift``; the static decode / encode helpers live
//  in the ``JsonApiClient+Decoding.swift`` extension.
//
//  Responsibilities:
//    - URL construction (`baseURL` + `path` + `filter[<key>]` + `include` + `page[limit]`)
//    - HTTP headers (Accept: application/vnd.api+json, Authorization: Bearer)
//    - Pagination via `links.next` as `AsyncThrowingStream<R, Error>`
//    - 4xx/5xx mapping into `JsonApiError`
//    - Optional 401-refresh hook (`onUnauthorized`) for transparent token refresh
//
//  Security and performance notes:
//    - TLS policy (1.2 minimum, 1.3 preferred) is set by the injected
//      session (default `URLSession.studAppHardened`); ATS additionally forbids
//      arbitrary cleartext loads.
//    - No PII in logs – Logger uses `privacy: .private` for header/body
//      content; only path + status are public.
//    - Server authority – the client does not interpret permissions and
//      simply propagates 401/403.
//    - Network efficiency – pagination is a stream; no full materialization
//      in memory; default `pageSize` 30.
//    - Hand-rolled decoder, no external dependency.
//

import Foundation
#if canImport(OSLog)
    import OSLog
#endif
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

// MARK: - Client

/// Central JSON:API client. Actor-isolated, `async`-first.
///
/// Use `fetch(_:at:filters:includes:)` for single requests and
/// `paginate(_:at:filters:includes:pageSize:)` for streamed collections;
/// ``currentUserId()`` resolves `/users/me` once per instance.
///
/// > **Important for Stud.IP 6.2:** There are **no** `/users/me/<rel>`
/// > aliases for sub-routes like `events`, `news`, `courses`. The real
/// > routes expect the user database ID (`/users/{id}/events`, etc.). Use
/// > ``currentUserId()`` for the lookup – the call is cached inside the
/// > actor, so there is at most **one** roundtrip to `/users/me` per
/// > `JsonApiClient` instance.
public actor JsonApiClient {
    // MARK: - State

    let baseURL: URL
    private let tokenProvider: @Sendable () async throws -> String
    let onUnauthorized: (@Sendable () async throws -> Void)?
    /// Optional hook fired when the plugin refuses the person's app access
    /// outright (`403` with a block or privileged code). Lets the app end the
    /// session and tell the person; the request still fails as usual. The
    /// token names the session the request started in. An answer that arrives
    /// after that session ended is not reported.
    let onAccessRefused: (@Sendable (AccessRefusal, SessionEpoch.Token) async -> Void)?
    /// Optional hook fired when a request fails with a reportable problem (a
    /// server error, or a plugin answer that says the app sent something
    /// wrong). Lets the app show the person a note they can hand to support –
    /// the request still fails as usual. A caller that recovers from the
    /// failure holds the report back (``ServerProblemHold``). The token names
    /// the session the request started in. See
    /// ``JsonApiError/reportableProblem``.
    let onProblem: (@Sendable (JsonApiServerProblem, SessionEpoch.Token) async -> Void)?
    /// Session generation; answers of an ended session reach neither hook.
    private let sessionEpoch: SessionEpoch
    /// The app's own version string, sent anonymously as `X-App-Version` on
    /// every request so the plugin can record it in its error log. Injected
    /// from the app layer (it reads the bundle), so this module never touches
    /// the app bundle and stays testable. `nil` or empty: header not sent.
    private let appVersion: String?
    private let session: URLSession
    private let logger: Logger

    /// Cache of the Stud.IP user ID for the current session – populated on
    /// the first ``currentUserId()`` call; no additional roundtrip after that.
    /// Intentionally non-persistent: a new `JsonApiClient` (e.g. after a
    /// token refresh or org switch) fetches the ID fresh.
    private var cachedUserId: String?

    /// Set while a `/users/me` roundtrip is in flight. The actor suspends
    /// during the fetch, so without this every concurrent caller would walk
    /// past the empty cache and start a request of its own – a cold start
    /// issued five.
    private var userIdTask: Task<String, Error>?

    /// The caller's own course memberships, shared by every consumer:
    /// file sync, course colours, lecturer role and the participant list all
    /// need the same unfiltered collection and filter it locally.
    private var cachedMemberships: [CourseMembershipResource]?
    private var membershipsFetchedAt: Date?
    private var membershipsTask: Task<[CourseMembershipResource], Error>?
    /// Number of the latest membership request; an older one that finishes
    /// later must not replace its result.
    private var membershipsRequest = 0

    /// How far the server clock is ahead of the device clock, from the `Date`
    /// header of the last answer; `nil` before the first one.
    private(set) var serverClockOffset: TimeInterval?
    private let now: @Sendable () -> Date

    /// How long the membership collection stays usable. Long enough to cover
    /// a start-up burst and normal browsing, short enough that a course
    /// joined in the Stud.IP web interface shows up without a restart.
    private static let membershipsLifetime: TimeInterval = 900

    /// Stud.IP documents `page[limit]=30` and names no upper bound. A probe
    /// against 6.2 answered 200 (up to 1000) without complaint, and fewer
    /// pages is the only lever the app has: each page's link comes from the
    /// previous answer, so the round trips are serial. 200 is deliberate
    /// rather than the highest accepted value – a page also has to be decoded
    /// and held in memory.
    ///
    /// The size lives on the client so the whole organisation shares one
    /// answer: once any service learns that this server refuses it, the
    /// others stop asking.
    private static let preferredPageSize = 200
    private static let documentedPageSize = 30

    /// Upper bound of any answer. Far above a full page of the largest
    /// resources; it keeps a broken server from filling the memory.
    static let maxResponseBytes = 32 * 1_024 * 1_024
    private var negotiatedPageSize = JsonApiClient.preferredPageSize

    // MARK: - Init

    /// - Parameters:
    ///   - baseURL: Base URL including `/jsonapi.php/v1/` (with trailing slash).
    ///   - tokenProvider: Closure delivering a valid access token. Invoked on
    ///       every request – eager refresh is the auth service's responsibility.
    ///   - onUnauthorized: Optional hook called **once** on HTTP 401 before
    ///       the request is retried with a fresh token. Typical:
    ///       `{ try await authService.refresh(for: orgId) }`. `nil` = no retry;
    ///       401 propagates directly (tests, special paths).
    ///   - onAccessRefused: Called when the plugin refuses the app access.
    ///   - onProblem: Called for a server failure the person can report.
    ///   - appVersion: Sent along with every request; `nil` sends none.
    ///   - sessionEpoch: Keeps both hooks silent for an ended session.
    ///   - session: URL session (default `.shared`). Tests inject a session
    ///       with `MockURLProtocol`.
    ///   - now: Source of the current time, for the rate-limit window. Tests
    ///       move it instead of waiting.
    public init(
        baseURL: URL,
        tokenProvider: @Sendable @escaping () async throws -> String,
        onUnauthorized: (@Sendable () async throws -> Void)? = nil,
        onAccessRefused: (@Sendable (AccessRefusal, SessionEpoch.Token) async -> Void)? = nil,
        onProblem: (@Sendable (JsonApiServerProblem, SessionEpoch.Token) async -> Void)? = nil,
        appVersion: String? = nil,
        sessionEpoch: SessionEpoch = .shared,
        session: URLSession = .studAppHardened,
        now: @Sendable @escaping () -> Date = { Date() }
    ) {
        self.baseURL = baseURL
        self.tokenProvider = tokenProvider
        self.onUnauthorized = onUnauthorized
        self.onAccessRefused = onAccessRefused
        self.onProblem = onProblem
        self.appVersion = appVersion
        self.sessionEpoch = sessionEpoch
        self.session = session
        self.now = now
        self.logger = Logger(subsystem: "de.studapp2.open", category: "jsonapi")
    }

    // MARK: - Public API

    /// Fetch a single JSON:API document. Depending on the response returns
    /// either `.single` or `.collection` as `JsonApiDocument.Payload`.
    public func fetch<R: JsonApiResource>(
        _ resource: R.Type,
        at path: String,
        filters: [String: String] = [:],
        includes: [String] = [],
        sort: String? = nil,
        fields: [String: [String]] = [:],
        pageSize: Int? = nil
    ) async throws -> JsonApiDocument<R> {
        let url = try Self.buildURL(
            base: self.baseURL,
            path: path,
            filters: filters,
            includes: includes,
            pageSize: pageSize,
            sort: sort,
            fields: fields
        )
        return try await self.performRequest(resource, url: url, attemptedRefresh: false)
    }

    /// ` page=<offset>+<limit>` for a paginated request, empty otherwise.
    /// Plain numbers, no filter values – a substring search rather than
    /// `URLComponents`, because this runs on every single request.
    private static func pagingSuffix(for url: URL) -> String {
        guard let query = url.query,
              let limit = queryValue(of: "page%5Blimit%5D", in: query)
              ?? queryValue(of: "page[limit]", in: query)
        else { return "" }
        let offset = Self.queryValue(of: "page%5Boffset%5D", in: query)
            ?? Self.queryValue(of: "page[offset]", in: query)
        return " page=\(offset ?? "0")+\(limit)"
    }

    /// Test hook for ``pagingSuffix(for:)`` – the log line itself cannot be
    /// asserted on.
    static func pagingSuffixForTesting(_ url: URL) -> String {
        self.pagingSuffix(for: url)
    }

    private static func queryValue(of key: String, in query: String) -> String? {
        guard let keyRange = query.range(of: key + "=") else { return nil }
        return String(query[keyRange.upperBound...].prefix { $0 != "&" })
    }

    /// The page size to request for a paginated collection.
    public func pageSize() -> Int {
        self.negotiatedPageSize
    }

    /// Falls back to the documented page size when `error` is the answer a
    /// server gives to a `page[limit]` it does not serve. Returns `true` when
    /// that actually lowered the size – then, and only then, is a retry of
    /// the same request worth it.
    ///
    /// A 400 can just as well come from a rejected `filter[updated_since]`,
    /// and that one names itself in the error payload – some sites
    /// do exactly this on the mailbox routes. Blaming the page size for it
    /// would lower the size for the whole organisation over something the
    /// page size never caused, and every other service would pay for it.
    /// So a self-identifying filter rejection is left to its own handling.
    ///
    /// A server error counts as well: a page the server cannot assemble
    /// surfaces as 500 rather than a polite refusal – a mailbox can answer
    /// that way after many seconds. Should the error have been
    /// transient instead, the fallback costs nothing but the documented
    /// default page size for the rest of the session.
    ///
    /// Deliberately not automatic inside `fetch(_:at:filters:includes:sort:fields:pageSize:)`:
    /// only the caller knows which of its parameters it can give up.
    @discardableResult
    public func demotePageSize(after error: any Error) -> Bool {
        guard DeltaSyncFilter.isUpdatedSinceRejection(error) == false,
              let apiError = error as? JsonApiError,
              [400, 422].contains(apiError.status) || (500 ... 504).contains(apiError.status),
              self.negotiatedPageSize != Self.documentedPageSize
        else { return false }
        self.negotiatedPageSize = Self.documentedPageSize
        self.logger.notice(
            "Server refused page[limit]=\(Self.preferredPageSize, privacy: .public) – using \(Self.documentedPageSize, privacy: .public) for this organisation"
        )
        return true
    }

    /// Returns the Stud.IP database ID of the currently logged-in user via
    /// `GET /users/me`. Cached inside the actor – from the second call per
    /// `JsonApiClient` instance no roundtrip is performed.
    ///
    /// Required because Stud.IP 6.2 does not offer `/users/me/<rel>` aliases
    /// for sub-routes – `users/{id}/events`, `users/{id}/news`, etc. expect
    /// the actual ID (otherwise HTTP 404).
    public func currentUserId() async throws -> String {
        if let cachedUserId { return cachedUserId }
        if let userIdTask { return try await userIdTask.value }
        // Unstructured on purpose: the task outlives a caller that gets
        // cancelled, so the other waiters still receive the id.
        let task = Task { try await self.resolveCurrentUserId() }
        self.userIdTask = task
        defer { self.userIdTask = nil }
        let id = try await task.value
        self.cachedUserId = id
        return id
    }

    /// The `/users/me` roundtrip itself. Only ``currentUserId()`` calls this,
    /// and only when no other call is already in flight.
    private func resolveCurrentUserId() async throws -> String {
        let doc: JsonApiDocument<UserMeResource> = try await fetch(
            UserMeResource.self,
            at: "users/me"
        )
        let id: String
        switch doc.data {
        case let .single(user):
            id = user.id
        case let .collection(users):
            guard let first = users.first else {
                throw JsonApiError(
                    status: -1,
                    code: "no_user",
                    title: "/users/me returned no user resource"
                )
            }
            id = first.id
        }
        return id
    }

    /// The caller's own course memberships (`GET /users/{id}/course-memberships`),
    /// one shared copy per client. Stud.IP offers no filtered variant that any
    /// of the consumers could use, so each of them would otherwise fetch the
    /// full collection – four times during a cold start.
    ///
    /// The rows are re-fetched once they are older than 15 minutes.
    ///
    /// - Parameter force: Asks the server in any case, e.g. after the person
    ///   joined or left a course. Joins no request already in flight either –
    ///   its answer may predate the change.
    public func ownCourseMemberships(force: Bool = false) async throws -> [CourseMembershipResource] {
        if force == false {
            if let fresh = self.freshMemberships { return fresh }
            if let membershipsTask { return try await membershipsTask.value }
        }
        self.membershipsRequest += 1
        let request = self.membershipsRequest
        let task = Task { try await self.fetchOwnCourseMemberships() }
        self.membershipsTask = task
        defer { if self.membershipsRequest == request { self.membershipsTask = nil } }
        let memberships = try await task.value
        if self.membershipsRequest == request {
            self.cachedMemberships = memberships
            self.membershipsFetchedAt = self.now()
        }
        return memberships
    }

    /// The shared copy while it is recent enough to answer without a request.
    private var freshMemberships: [CourseMembershipResource]? {
        guard let membershipsFetchedAt,
              self.now().timeIntervalSince(membershipsFetchedAt) < Self.membershipsLifetime
        else { return nil }
        return self.cachedMemberships
    }

    private func fetchOwnCourseMemberships() async throws -> [CourseMembershipResource] {
        let userId = try await self.currentUserId()
        let path = "users/\(userId)/course-memberships"
        let hold = ServerProblemHold()
        do {
            return try await hold.during {
                try await self.collectPages(
                    CourseMembershipResource.self, at: path, pageSize: self.negotiatedPageSize
                )
            }
        } catch {
            guard self.demotePageSize(after: error) else {
                await hold.release()
                throw error
            }
            return try await self.collectPages(
                CourseMembershipResource.self, at: path, pageSize: self.negotiatedPageSize
            )
        }
    }

    /// Stream over a paginated collection. Follows `links.next` while one is
    /// set – terminates cleanly when `next == nil`.
    ///
    /// `nonisolated` so the stream can be created synchronously; the
    /// individual page fetches re-enter the actor via `await`.
    public nonisolated func paginate<R: JsonApiResource>(
        _ resource: R.Type,
        at path: String,
        filters: [String: String] = [:],
        includes: [String] = [],
        pageSize: Int = 30,
        sort: String? = nil,
        fields: [String: [String]] = [:]
    ) -> AsyncThrowingStream<R, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                do {
                    let firstURL = try await self.buildPaginationURL(
                        path: path,
                        filters: filters,
                        includes: includes,
                        pageSize: pageSize,
                        sort: sort,
                        fields: fields
                    )
                    try await self.yieldPages(resource, from: firstURL, into: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Walks a paginated collection page by page and hands each page to
    /// `handle`. Returning `false` ends the walk before the next request –
    /// unlike `paginate(_:at:filters:includes:pageSize:sort:fields:)`, whose
    /// producer runs ahead of the consumer. Use it when a page's content
    /// decides whether the rest is worth fetching, e.g. a mailbox refresh that
    /// stops once a page carries nothing new.
    public func walkPages<R: JsonApiResource>(
        _ resource: R.Type,
        at path: String,
        filters: [String: String] = [:],
        pageSize: Int = 30,
        handle: ([R]) async -> Bool
    ) async throws {
        try await self.walkPages(resource, at: path, filters: filters, pageSize: pageSize) { page, _ in
            await handle(page)
        }
    }

    /// Like ``walkPages(_:at:filters:pageSize:handle:)``, but asks for the
    /// related resources in `includes` (`?include=…`) and hands each page's
    /// `included` compound resources to `handle` along with the page.
    ///
    /// Throws `JsonApiError.incompletePaging` after the last page it could
    /// fetch when the server names a further one that must not be fetched.
    public func walkPages<R: JsonApiResource>(
        _ resource: R.Type,
        at path: String,
        filters: [String: String] = [:],
        includes: [String] = [],
        pageSize: Int = 30,
        handle: ([R], [AnyJsonApiResource]) async -> Bool
    ) async throws {
        let firstURL = try self.buildPaginationURL(
            path: path, filters: filters, includes: includes, pageSize: pageSize, sort: nil, fields: [:]
        )
        var pages = PaginationGuard(first: firstURL)
        var nextURL: URL? = firstURL
        while let url = nextURL, Task.isCancelled == false {
            let doc = try await self.performRequest(resource, url: url, attemptedRefresh: false)
            guard await handle(doc.data.items, doc.included) else { return }
            nextURL = try self.nextPage(doc.links?.next, admittedBy: &pages)
        }
    }

    /// Fetches pages starting at `firstURL` and yields their primary
    /// resources until `links.next` runs out or the task is cancelled.
    private func yieldPages<R: JsonApiResource>(
        _ resource: R.Type,
        from firstURL: URL,
        into continuation: AsyncThrowingStream<R, Error>.Continuation
    ) async throws {
        var pages = PaginationGuard(first: firstURL)
        var nextURL: URL? = firstURL
        while let url = nextURL, Task.isCancelled == false {
            let doc = try await self.performRequest(resource, url: url, attemptedRefresh: false)
            for item in doc.data.items {
                continuation.yield(item)
            }
            nextURL = try self.nextPage(doc.links?.next, admittedBy: &pages)
        }
    }

    /// Fetches **every** page of a paginated collection and returns the
    /// flattened primary resources together with the de-duplicated
    /// `included` compound resources (from `?include=…`).
    ///
    /// Use this instead of `paginate(_:at:filters:includes:pageSize:)` when
    /// you need the related data that streaming cannot surface – e.g. a
    /// course-membership's `user` → display name.
    ///
    /// The result is the whole collection, so callers may replace or prune
    /// cached rows with it; a chain that ends too soon throws
    /// `JsonApiError.incompletePaging`. With `allowsPartial` it returns the
    /// pages before that instead; such a result is for display only.
    public func fetchAllPages<R: JsonApiResource>(
        _ resource: R.Type,
        at path: String,
        filters: [String: String] = [:],
        includes: [String] = [],
        pageSize: Int = 30,
        sort: String? = nil,
        fields: [String: [String]] = [:],
        allowsPartial: Bool = false
    ) async throws -> (resources: [R], included: [AnyJsonApiResource]) {
        var resources: [R] = []
        var included: [AnyJsonApiResource] = []
        var includedSeen: Set<String> = []
        let firstURL = try self.buildPaginationURL(
            path: path,
            filters: filters,
            includes: includes,
            pageSize: pageSize,
            sort: sort,
            fields: fields
        )
        var pages = PaginationGuard(first: firstURL)
        var nextURL: URL? = firstURL

        while let url = nextURL {
            if Task.isCancelled { throw CancellationError() }
            let doc = try await self.performRequest(resource, url: url, attemptedRefresh: false)
            resources.append(contentsOf: doc.data.items)
            for inc in doc.included where includedSeen.insert("\(inc.type):\(inc.id)").inserted {
                included.append(inc)
            }
            do {
                nextURL = try self.nextPage(doc.links?.next, admittedBy: &pages)
            } catch JsonApiError.incompletePaging where allowsPartial {
                break
            }
        }
        return (resources, included)
    }

    // MARK: - Write paths

    /// JSON:API `POST` with body. Creates a new resource and returns the
    /// server's representation (usually HTTP 201).
    ///
    /// - Parameters:
    ///   - resource: Expected response resource (decoder target).
    ///   - body: ``JsonApiWriteBody`` with `type`, `attributes` and optional
    ///       relationships. POST does **not** send an `id` – the server
    ///       assigns it.
    ///   - path: Path relative to `baseURL`, e.g. `"messages"`.
    public func post<R: JsonApiResource>(
        _ resource: R.Type,
        body: JsonApiWriteBody,
        at path: String
    ) async throws -> JsonApiDocument<R> {
        let url = try Self.buildURL(base: self.baseURL, path: path, filters: [:], includes: [], pageSize: nil)
        let payload = try Self.encodeWriteBody(body, includeId: nil)
        return try await self.performRequest(
            resource,
            method: "POST",
            url: url,
            body: payload,
            extraHeaders: ["Content-Type": "application/vnd.api+json"],
            attemptedRefresh: false
        )
    }

    /// JSON:API `PATCH` with a sparse field set. Sends **only** the supplied
    /// fields – Stud.IP 6.2 requires this (e.g. `PATCH /messages/{id}` only
    /// accepts `is-read`, all other fields are immutable).
    ///
    /// - Parameters:
    ///   - resource: Expected response resource.
    ///   - id: Resource ID (must be repeated in the body – JSON:API spec).
    ///   - type: Resource type, e.g. `"messages"` (required body field).
    ///   - fields: Exactly the attributes to be changed.
    ///   - path: Path relative to `baseURL`, e.g. `"messages/abc"`.
    public func patch<R: JsonApiResource>(
        _ resource: R.Type,
        id: String,
        type: String,
        fields: [String: AnyJsonApiValue],
        at path: String
    ) async throws -> JsonApiDocument<R> {
        let url = try Self.buildURL(base: self.baseURL, path: path, filters: [:], includes: [], pageSize: nil)
        let body = JsonApiWriteBody(type: type, attributes: fields)
        let payload = try Self.encodeWriteBody(body, includeId: id)
        return try await self.performRequest(
            resource,
            method: "PATCH",
            url: url,
            body: payload,
            extraHeaders: ["Content-Type": "application/vnd.api+json"],
            attemptedRefresh: false
        )
    }

    /// JSON:API `PATCH` whose answer is not decoded – for routes that reply
    /// `204 No Content` (Stud.IP's `blubber-comments`).
    public func patchWithoutResponse(
        id: String,
        type: String,
        fields: [String: AnyJsonApiValue],
        at path: String
    ) async throws {
        let url = try Self.buildURL(base: self.baseURL, path: path, filters: [:], includes: [], pageSize: nil)
        let body = JsonApiWriteBody(type: type, attributes: fields)
        let payload = try Self.encodeWriteBody(body, includeId: id)
        try await self.performVoidRequest(
            method: "PATCH",
            url: url,
            body: payload,
            extraHeaders: ["Content-Type": "application/vnd.api+json"],
            attemptedRefresh: false
        )
    }

    /// Writes a to-many relationship (`POST`/`PATCH`/`DELETE` on
    /// `…/relationships/<name>`) with a resource-identifier array and no
    /// decoded answer – Stud.IP replies `204`.
    public func writeRelationship(
        method: String,
        type: String,
        ids: [String],
        at path: String
    ) async throws {
        let url = try Self.buildURL(base: self.baseURL, path: path, filters: [:], includes: [], pageSize: nil)
        let payload = try JSONSerialization.data(
            withJSONObject: ["data": ids.map { ["type": type, "id": $0] }],
            options: []
        )
        try await self.performVoidRequest(
            method: method,
            url: url,
            body: payload,
            extraHeaders: ["Content-Type": "application/vnd.api+json"],
            attemptedRefresh: false
        )
    }

    /// `DELETE` without response decoding. Accepts both 204 No Content and
    /// 200 with body. 4xx/5xx are translated into ``JsonApiError``.
    public func delete(at path: String) async throws {
        let url = try Self.buildURL(base: self.baseURL, path: path, filters: [:], includes: [], pageSize: nil)
        try await self.performVoidRequest(
            method: "DELETE",
            url: url,
            body: nil,
            extraHeaders: [:],
            attemptedRefresh: false
        )
    }

    /// Multipart upload (`POST` with `multipart/form-data`). Returns the
    /// resource created by the server.
    ///
    /// Automatically sets:
    /// - `Content-Type: multipart/form-data; boundary=<…>`
    /// - `Slug: <urlencoded-filename>` (Stud.IP convention)
    /// - `Accept: application/vnd.api+json`
    ///
    /// CRLF in `filename` is rejected (header-injection protection);
    /// MIME allowlist and path sanitization are the caller's
    /// responsibility.
    public func upload<R: JsonApiResource>(
        _ resource: R.Type,
        multipart: MultipartUpload,
        at path: String
    ) async throws -> JsonApiDocument<R> {
        // Swift treats CRLF (`\r\n`) as a single extended grapheme cluster,
        // so `String.contains("\r")` would incorrectly return `false` for
        // the classic header-injection vector `Foo\r\nX-Injected:`. Drop
        // down to `unicodeScalars` – that checks per code point.
        if multipart.filename.unicodeScalars.contains(where: { $0 == "\r" || $0 == "\n" }) {
            throw JsonApiError(
                status: -1,
                code: "invalid_filename",
                title: "Slug header must not contain CR/LF",
                detail: "Header injection protection"
            )
        }
        let url = try Self.buildURL(base: self.baseURL, path: path, filters: [:], includes: [], pageSize: nil)
        let boundary = "studapp-boundary-\(UUID().uuidString)"
        let body = Self.encodeMultipart(multipart, boundary: boundary)
        let slug = Self.slugEncode(multipart.filename)
        return try await self.performRequest(
            resource,
            method: "POST",
            url: url,
            body: body,
            extraHeaders: [
                "Content-Type": "multipart/form-data; boundary=\(boundary)",
                "Slug": slug
            ],
            attemptedRefresh: false
        )
    }

    // MARK: - Private (actor-isolated)

    /// Shared transport for all decoding paths (GET/POST/PATCH/UPLOAD).
    /// The 401 refresh hook is triggered at most once.
    private func performRequest<R: JsonApiResource>(
        _ resource: R.Type,
        method: String = "GET",
        url: URL,
        body: Data? = nil,
        extraHeaders: [String: String] = [:],
        attemptedRefresh: Bool
    ) async throws -> JsonApiDocument<R> {
        let (status, data) = try await send(
            method: method,
            url: url,
            body: body,
            extraHeaders: extraHeaders
        )
        if status == 401, attemptedRefresh == false, let hook = onUnauthorized {
            try await hook()
            return try await self.performRequest(
                resource,
                method: method,
                url: url,
                body: body,
                extraHeaders: extraHeaders,
                attemptedRefresh: true
            )
        }
        guard (200 ..< 300).contains(status) else {
            throw Self.parseError(status: status, data: data)
        }
        return try Self.decodeDocument(R.self, from: data)
    }

    /// Transport for DELETE – no decoder step, accepts empty bodies.
    /// The 401 refresh hook is triggered at most once.
    private func performVoidRequest(
        method: String,
        url: URL,
        body: Data?,
        extraHeaders: [String: String],
        attemptedRefresh: Bool
    ) async throws {
        let (status, data) = try await send(
            method: method,
            url: url,
            body: body,
            extraHeaders: extraHeaders
        )
        if status == 401, attemptedRefresh == false, let hook = onUnauthorized {
            try await hook()
            try await self.performVoidRequest(
                method: method,
                url: url,
                body: body,
                extraHeaders: extraHeaders,
                attemptedRefresh: true
            )
            return
        }
        guard (200 ..< 300).contains(status) else {
            throw Self.parseError(status: status, data: data)
        }
    }

    /// Performs a request and returns the status + body. Header setup and
    /// transport-error mapping live here; 401 refresh and status mapping
    /// are caller responsibilities (see `performRequest` / `performVoidRequest`).
    ///
    /// `internal` (instead of `private`) so extensions in the same module
    /// (e.g. ``JsonApiClient/fetchUserSchedule(userId:semesterTimestamp:)``
    /// in `JsonApiClient+Schedule.swift`) can reuse the transport without
    /// duplicating `send`.
    func send(
        method: String,
        url: URL,
        body: Data?,
        extraHeaders: [String: String]
    ) async throws -> (status: Int, body: Data) {
        let answer = try await self.sendDetailed(method: method, url: url, body: body, extraHeaders: extraHeaders)
        return (answer.status, answer.body)
    }

    /// ``send(method:url:body:extraHeaders:)`` that also hands back the
    /// response headers and stops reading a body that grows beyond `limit`
    /// bytes (thrown as `JsonApiError` with code `too_large`).
    func sendDetailed(
        method: String,
        url: URL,
        body: Data?,
        extraHeaders: [String: String],
        limit: Int = JsonApiClient.maxResponseBytes
    ) async throws -> (status: Int, body: Data, response: HTTPURLResponse) {
        let epoch = self.sessionEpoch.current
        let request = try await self.makeRequest(method: method, url: url, body: body, extraHeaders: extraHeaders)

        // First request after launch is a useful proxy for "init / sync
        // wave actually started talking to the server". `eventOnce` is
        // a no-op on every subsequent call so the hot path stays cheap.
        BootTimeline.shared.eventOnce(BootPhase.firstJsonApiRequest)

        // PII-safe logging: only method + path, no query (can contain filters
        // with org / user IDs – not PII by definition, but we log
        // conservatively). The paging numbers are the exception: without them
        // a walk over a course with nine hundred files is an unreadable wall
        // of identical lines, indistinguishable from a walk that never ends.
        self.logger.debug(
            "→ \(method, privacy: .public) \(url.path, privacy: .private(mask: .hash))\(Self.pagingSuffix(for: url), privacy: .public)"
        )

        let (data, http) = try await self.transport(request, limit: limit)
        if let serverTime = http.value(forHTTPHeaderField: "Date").flatMap(Self.parseHttpDate) {
            self.serverClockOffset = serverTime.timeIntervalSince(self.now())
        }
        let status = http.statusCode
        self.logger.debug("← \(status) \(url.path, privacy: .private(mask: .hash))")
        if status >= 400 { await self.notifyApp(of: Self.parseError(status: status, data: data), epoch: epoch) }
        // Rate limits surface here so every caller's error carries the
        // server-requested wait for the sync layer's backoff.
        if status == 429 {
            throw Self.parseError(
                status: status,
                data: data,
                retryAfter: Self.parseRetryAfter(http.value(forHTTPHeaderField: "Retry-After"))
            )
        }
        return (status, data, http)
    }

    /// The signed request with the headers every call carries.
    private func makeRequest(
        method: String,
        url: URL,
        body: Data?,
        extraHeaders: [String: String]
    ) async throws -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/vnd.api+json", forHTTPHeaderField: "Accept")
        // The app's own version, anonymous: the plugin keeps it only in its
        // error log, never tied to a person or device. Nothing else about the
        // build or the device travels along.
        request.announceAppVersion(self.appVersion)
        for (key, value) in extraHeaders {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let token = try await tokenProvider()
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpBody = body
        }
        return request
    }

    /// Loads `request` and maps what went wrong on the way: a cancelled task,
    /// a body above `limit`, or a server that could not be reached.
    private func transport(_ request: URLRequest, limit: Int) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await self.load(request, limit: limit)
        } catch let urlError as URLError where urlError.code == .cancelled {
            // Task cancellation (e.g. SwiftUI discarded the pull-to-refresh
            // task because the user pulled again or the view went away).
            // Not a real error – propagate as `CancellationError` so callers
            // can distinguish this from a transport error (`try await`
            // typically swallows `CancellationError` with
            // `catch is CancellationError { return }`).
            throw CancellationError()
        } catch is CancellationError {
            throw CancellationError()
        } catch let tooLarge as JsonApiError where tooLarge.code == "too_large" {
            // A body above the caller's limit is rejected content, not a
            // network failure.
            throw tooLarge
        } catch {
            // URLSession error (offline, DNS, ATS block) → unified transport error.
            // `error.localizedDescription` may contain localized text – goes
            // into `detail`, but not into the log (PII protection for any URLs).
            throw JsonApiError(
                status: -1,
                code: Self.neverSent(error) ? JsonApiError.notSentCode : JsonApiError.transportCode,
                title: "Network unavailable",
                detail: error.localizedDescription
            )
        }

        guard let http = response as? HTTPURLResponse else {
            throw JsonApiError(
                status: -1,
                code: "non_http",
                title: "Non-HTTP response"
            )
        }
        return (data, http)
    }

    /// Whether the connection never came about, so the server cannot have seen
    /// the request. A timeout or a dropped connection leaves that open.
    private static func neverSent(_ error: Error) -> Bool {
        let codes: Set<URLError.Code> = [
            .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed
        ]
        return (error as? URLError).map { codes.contains($0.code) } ?? false
    }

    /// Tells the app about a failed answer it has to act on, here at the
    /// single choke point; the request still fails as the caller maps it.
    /// An answer of an ended session concerns nobody any more.
    private func notifyApp(of error: JsonApiError, epoch: SessionEpoch.Token) async {
        guard self.sessionEpoch.isCurrent(epoch) else { return }
        // The plugin refuses the person's app access outright: the session
        // ends with a clear notice.
        if let refusal = error.appAccessRefusal {
            await self.onAccessRefused?(refusal, epoch)
        }
        // A failure the app would otherwise swallow: the person gets a note
        // they can report, unless the caller holds it back.
        if let onProblem = self.onProblem, let problem = error.reportableProblem {
            await ServerProblemHold.deliver { await onProblem(problem, epoch) }
        }
    }

    /// One transfer, bounded by `limit`.
    private func load(_ request: URLRequest, limit: Int) async throws -> (Data, URLResponse) {
        do {
            return try await self.session.loadData(for: request, limit: limit)
        } catch is ResponseTooLarge {
            throw JsonApiError(status: -1, code: "too_large", title: "Response too large")
        }
    }

    private func buildPaginationURL(
        path: String,
        filters: [String: String],
        includes: [String],
        pageSize: Int,
        sort: String? = nil,
        fields: [String: [String]] = [:]
    ) throws -> URL {
        try Self.buildURL(
            base: self.baseURL,
            path: path,
            filters: filters,
            includes: includes,
            pageSize: pageSize,
            sort: sort,
            fields: fields
        )
    }

    /// The page after the one that carried `next`, `nil` at the end of the
    /// collection. Throws when `next` names a page that must not be fetched:
    /// the pages so far are not the whole collection then.
    func nextPage(_ next: String?, admittedBy pages: inout PaginationGuard) throws -> URL? {
        guard let next else { return nil }
        guard let url = self.resolvePaginationLink(next), pages.admit(url) else {
            self.logger.error("Paging ended early: the next page is refused")
            throw JsonApiError.incompletePaging
        }
        return url
    }

    /// The address of the next page, or `nil` when `next` leaves the site.
    ///
    /// Every request carries the bearer token, so a server-supplied link has
    /// to stay on the origin and below the base path of the site: a hostile
    /// or misconfigured instance could otherwise send the token to another
    /// host, or to another Stud.IP on the same one.
    func resolvePaginationLink(_ next: String) -> URL? {
        guard let candidate = URL(string: next, relativeTo: self.baseURL)?.absoluteURL,
              candidate.user == nil,
              SiteURLs.isSameSite(candidate, as: self.baseURL)
        else { return nil }
        return candidate
    }
}

/// Bounds a `links.next` walk: a self-referential or cycling chain (server
/// bug or hostile) stops at the first repeated URL or after
/// ``maxPages`` pages.
struct PaginationGuard {
    /// Hard cap on pages fetched in one walk.
    static let maxPages = 500

    private var visited: Set<String>

    /// Starts a walk at `first`.
    init(first: URL) {
        self.visited = [first.absoluteString]
    }

    /// `true` when `url` may be fetched; records it as visited.
    mutating func admit(_ url: URL) -> Bool {
        guard self.visited.count < Self.maxPages else { return false }
        return self.visited.insert(url.absoluteString).inserted
    }
}

extension JsonApiError {
    /// The server named a next page that must not be fetched: outside the
    /// site, fetched before, or beyond ``PaginationGuard/maxPages``.
    static let incompletePaging = JsonApiError(
        status: -1, code: "incomplete_paging", title: "Paging ended early"
    )

    /// Lets `catch` name an error by value.
    static func ~= (pattern: JsonApiError, error: any Error) -> Bool {
        (error as? JsonApiError) == pattern
    }
}

extension JsonApiDocument.Payload {
    /// The primary resources, whether the document carried one or many.
    var items: [Primary] {
        switch self {
        case let .single(item): [item]
        case let .collection(items): items
        }
    }
}
