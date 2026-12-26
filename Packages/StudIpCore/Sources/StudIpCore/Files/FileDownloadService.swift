//
//  FileDownloadService.swift
//  StudIpCore / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  File download via URLSession.
//
//  Responsibilities:
//    - Local cache directory per org (`<AppSupport>/files/<orgId>/`)
//      with backup exclusion.
//    - `download(_:)` serves the cached copy while it matches the
//      FileRef's server `chdate`; a replaced file is fetched again.
//    - Server-authority check: `is-downloadable == false` → download
//      blocked.
//    - Path-traversal-safe local filenames – the domain mapper
//      (``PathSanitizer``) has already filtered `name`; we additionally
//      use a per-file-ref subfolder so collisions between FileRefs with
//      the same name are impossible.
//
//  Intentionally NOT in this stage:
//    - Resume / range requests (Stud.IP supports them).
//    - Real-time progress updates (URLSessionDelegate pattern).
//      The current UI shows a spinner during the `await` call;
//      cancel works via task cancellation (URLSession then aborts
//      the download with `URLError.cancelled`).
//

import Foundation
#if canImport(OSLog)
    import OSLog
#endif
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Downloads course files and serves them from a per-organisation cache.
///
/// The cache is bounded and trimmed after every successful download, so a
/// long session cannot grow it without limit; see `maxCacheSize`. Logging
/// out purges the organisation's cache entirely.
public actor FileDownloadService {
    /// Cache size limit (default 200 MB per org). Checked after every
    /// successful download; if the local org cache exceeds the limit, the
    /// oldest files (LRU by `contentAccessDate`) are deleted until the
    /// cache falls below the limit again. Tests can inject a smaller value.
    public static let defaultMaxCacheSize: Int64 = 200 * 1_024 * 1_024

    private let session: URLSession
    private let baseDir: URL
    private let fileManager: FileManager
    private let fileRefRepository: (any FileRefRepository)?
    private let matomoClient: (any MatomoClient)?
    private let tokenProvider: (@Sendable (_ orgId: String) async throws -> String)?
    private let onUnauthorized: (@Sendable (_ orgId: String) async throws -> Void)?
    private let maxCacheSize: Int64
    private let appVersion: String?
    /// Session generation; a download finishing after a logout is not
    /// moved into the cache.
    private let sessionEpoch: SessionEpoch
    private let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "files.download"
    )

    /// - Parameters:
    ///   - session: Standard `URLSession`. Must respect
    ///     `NSAppTransportSecurity` – TLS 1.2 minimum, TLS 1.3 preferred.
    ///   - baseDir: Root directory for all downloads.
    ///     Default: `<AppSupport>/Offline/files/`.
    ///   - fileManager: `.default` by default. Tests inject a temporary mock.
    ///   - fileRefRepository: Optional repository whose
    ///     ``FileRefRepository/markOpened(id:orgId:)`` is called
    ///     best-effort after every successful open (download or cache
    ///     hit). Feeds the "Recently opened" section in the recent-files
    ///     overview. Errors are swallowed – the stamp is UI comfort, not
    ///     a correctness signal.
    ///   - matomoClient: Optional telemetry client.
    ///     Sends `Files.downloaded` with a MIME-type bucket after every
    ///     successful download. **Never** filenames – only the bucket
    ///     (`pdf` / `docx` / …) is emitted.
    ///   - tokenProvider: Closure that returns a fresh OAuth2 bearer
    ///     token for an `orgId`. Set on the `Authorization: Bearer …`
    ///     header on download.
    ///     **Required in production**, otherwise Stud.IP's
    ///     `/sendfile.php` redirects to the HTML login page whose body
    ///     would then be incorrectly cached as the file content. Optional
    ///     only for tests that do not cover the auth path.
    ///   - onUnauthorized: Called once when the server answers 401 – the
    ///     access token was revoked or expired early. It refreshes the
    ///     token; the download is then repeated once with a fresh one.
    ///   - maxCacheSize: Upper bound of the download cache in bytes; the
    ///     oldest files go once a new one would pass it.
    ///   - sessionEpoch: Session generation checked before a finished
    ///     download is moved into the cache.
    ///   - appVersion: The app's version, announced with every download.
    public init(
        session: URLSession = .studAppHardened,
        baseDir: URL? = nil,
        fileManager: FileManager = .default,
        fileRefRepository: (any FileRefRepository)? = nil,
        matomoClient: (any MatomoClient)? = nil,
        tokenProvider: (@Sendable (_ orgId: String) async throws -> String)? = nil,
        onUnauthorized: (@Sendable (_ orgId: String) async throws -> Void)? = nil,
        maxCacheSize: Int64 = FileDownloadService.defaultMaxCacheSize,
        sessionEpoch: SessionEpoch = .shared,
        appVersion: String? = nil
    ) {
        self.session = session
        self.fileManager = fileManager
        self.baseDir = baseDir ?? Self.defaultBaseDir(fileManager: fileManager)
        self.fileRefRepository = fileRefRepository
        self.matomoClient = matomoClient
        self.tokenProvider = tokenProvider
        self.onUnauthorized = onUnauthorized
        self.maxCacheSize = maxCacheSize
        self.sessionEpoch = sessionEpoch
        self.appVersion = appVersion
    }

    /// Returns the local URL of a file that has already been downloaded,
    /// or `nil` if it is not in the cache yet.
    public func localUrl(for fileRef: FileRef) -> URL? {
        let path = self.localPath(for: fileRef)
        return self.fileManager.fileExists(atPath: path.path) ? path : nil
    }

    /// Downloads a file unless the cache already holds its current
    /// version. Returns the local URL of the file. Repeat calls cost
    /// nothing while the server `chdate` is unchanged; a file replaced on
    /// the server (same id and name, new `chdate`) is fetched again, and
    /// the old copy stays in use only while the server cannot deliver the
    /// new one (see `servesStaleCopy(on:)`).
    ///
    /// **OAuth2-capable route:** we use
    /// `GET <jsonApiBaseUrl>/file-refs/{id}/content` (JSON:API stream
    /// download). Stud.IP's `meta.download-url` points to the legacy
    /// `/sendfile.php` PHP endpoint, which only accepts browser cookie
    /// sessions and silently ignores our OAuth2 bearer token (no 401 –
    /// it redirects to the HTML login page). The JSON:API content route
    /// goes through the same OAuth2 middleware as all other
    /// `/jsonapi.php/v1/*` paths.
    ///
    /// - Parameters:
    ///   - fileRef: Server record. ``FileRef/isDownloadable`` must be
    ///     `true` (server authority).
    ///   - jsonApiBaseUrl: JSON:API base URL of the org (with trailing
    ///     slash), typically via ``Organization/jsonApiBaseUrl`` from the
    ///     active `SessionState` snapshot.
    public func download(_ fileRef: FileRef, jsonApiBaseUrl: URL) async throws -> URL {
        guard fileRef.isDownloadable else {
            throw FileDownloadError.notDownloadable
        }
        var cached = self.localUrl(for: fileRef)
        if let copy = cached, Self.serverOutputLength(at: copy, fileRef: fileRef) != nil {
            // A copy cached before the PHP-warning check: it is not the file.
            self.evict(fileRefIds: [fileRef.id], orgId: fileRef.orgId)
            cached = nil
        }
        if let cached, self.isCurrent(cached, for: fileRef) {
            // Already-materialised files stay openable offline.
            await self.touchOpened(fileRef)
            return cached
        }

        // Captured before the request: a sign-out while it runs must keep
        // the previous account's file out of the cache.
        let epoch = self.sessionEpoch.current
        let destination: URL
        do {
            destination = try await self.fetch(fileRef, jsonApiBaseUrl: jsonApiBaseUrl, epoch: epoch)
        } catch let error as FileDownloadError {
            if Self.withdrawsAccess(error) {
                // Withdrawn or deleted on the server: must not stay readable offline.
                self.evict(fileRefIds: [fileRef.id], orgId: fileRef.orgId)
                throw error
            }
            // The server cannot deliver right now: an outdated copy is still
            // better than none.
            guard let cached, Self.servesStaleCopy(on: error) else { throw error }
            self.logger.notice("Serving the cached copy – the newer version could not be fetched")
            await self.touchOpened(fileRef)
            return cached
        }

        await self.touchOpened(fileRef)
        await self.trackDownload(fileRef)
        try? self.trimCache(forOrgId: fileRef.orgId, keeping: fileRef.id)
        return destination
    }

    /// Failures after which the outdated copy is served: the server cannot
    /// deliver right now – no connection, a server error (5xx), a body
    /// that was rejected as incomplete (reported as `.transport`) or one
    /// spoilt by PHP warnings. An auth failure (401, login redirect) or a
    /// refusal (403, 404) never serves it.
    nonisolated static func servesStaleCopy(on error: FileDownloadError) -> Bool {
        switch error {
        case .transport, .serverOutput: true
        case let .httpError(status): (500 ..< 600).contains(status)
        default: false
        }
    }

    /// Failures that mean the file was withdrawn (403) or deleted (404) on
    /// the server – the cached copy and its stamp are evicted.
    nonisolated static func withdrawsAccess(_ error: FileDownloadError) -> Bool {
        error == .httpError(status: 403) || error == .httpError(status: 404)
    }

    /// One content request, repeated once with a refreshed token when the
    /// server answers 401: an access token can die before its `exp`
    /// (revoked, server restart), and after a long background phase the
    /// first download would otherwise always fail.
    private func fetch(_ fileRef: FileRef, jsonApiBaseUrl: URL, epoch: SessionEpoch.Token) async throws -> URL {
        var request = try await self.makeContentRequest(for: fileRef, jsonApiBaseUrl: jsonApiBaseUrl)
        var (tmp, response) = try await self.performDownload(request)
        if (response as? HTTPURLResponse)?.statusCode == 401, let onUnauthorized {
            try? self.fileManager.removeItem(at: tmp)
            do {
                try await onUnauthorized(fileRef.orgId)
            } catch {
                self.logger.error("Token refresh after 401 failed – \(error.localizedDescription, privacy: .public)")
                throw FileDownloadError.httpError(status: 401)
            }
            request = try await self.makeContentRequest(for: fileRef, jsonApiBaseUrl: jsonApiBaseUrl)
            (tmp, response) = try await self.performDownload(request)
        }
        try self.assertHTTPSuccess(response, tmp: tmp)
        try self.assertNotAuthRedirect(tmp: tmp, response: response, fileRef: fileRef)
        try self.assertCompleteBody(tmp: tmp, response: response, fileRef: fileRef)
        try self.dropServerOutput(tmp: tmp, fileRef: fileRef)
        let destination = try self.moveDownload(tmp: tmp, fileRef: fileRef, epoch: epoch)
        self.recordVersion(of: fileRef)
        return destination
    }

    // MARK: - Version stamp

    /// Name of the per-file-ref stamp holding the server `chdate` of the
    /// cached copy. Hidden, so neither the size accounting nor the LRU trim
    /// counts it.
    static let versionStampName = ".chdate"

    private func versionStamp(for fileRef: FileRef) -> URL {
        self.localPath(for: fileRef)
            .deletingLastPathComponent()
            .appendingPathComponent(Self.versionStampName)
    }

    /// Whether `cached` is the version the FileRef describes. A copy without
    /// a stamp (downloaded before stamps existed) counts as outdated, so it
    /// is fetched once more and stamped.
    private func isCurrent(_ cached: URL, for fileRef: FileRef) -> Bool {
        guard
            let data = self.fileManager.contents(atPath: self.versionStamp(for: fileRef).path),
            let text = String(data: data, encoding: .utf8),
            let stamped = TimeInterval(text)
        else { return false }
        return abs(stamped - fileRef.chdate.timeIntervalSinceReferenceDate) < 0.001
    }

    private func recordVersion(of fileRef: FileRef) {
        let stamp = String(fileRef.chdate.timeIntervalSinceReferenceDate)
        // Best effort: without a stamp the next open fetches again, which is
        // slower but never wrong.
        _ = self.fileManager.createFile(atPath: self.versionStamp(for: fileRef).path, contents: Data(stamp.utf8))
    }

    /// Drops the cached copies of the given FileRefs – they were replaced or
    /// deleted on the server. Called with a sync run's updated and removed
    /// ids, so an outdated copy is not even offered offline any more and a
    /// deleted file does not linger on disk.
    public func evict(fileRefIds: Set<String>, orgId: String) {
        for id in fileRefIds {
            let dir = self.entryDirectory(forFileRefId: id, orgId: orgId)
            guard self.fileManager.fileExists(atPath: dir.path) else { continue }
            try? self.fileManager.removeItem(at: dir)
        }
    }

    /// Build the JSON:API content request, e.g.
    /// `http://localhost:8062/jsonapi.php/v1/` + `file-refs/<id>/content`,
    /// with an OAuth2 bearer when a token provider is wired.
    ///
    /// Stud.IP's `/sendfile.php` needs either a browser session (cookies we
    /// do not have) or a bearer token. Without it the server silently
    /// redirects to the login page and `URLSession` would persist the HTML
    /// page as if it were the file content.
    private func makeContentRequest(
        for fileRef: FileRef,
        jsonApiBaseUrl: URL
    ) async throws -> URLRequest {
        let url = jsonApiBaseUrl
            .appendingPathComponent("file-refs", isDirectory: true)
            .appendingPathComponent(fileRef.id, isDirectory: true)
            .appendingPathComponent("content")
        // PII protection: URL may contain a signed token in the query –
        // only log the path, not the query string.
        self.logger.debug("⬇︎ \(url.path, privacy: .private(mask: .hash))")

        var request = URLRequest(url: url)
        request.announceAppVersion(self.appVersion)
        guard let tokenProvider else { return request }
        do {
            let token = try await tokenProvider(fileRef.orgId)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        } catch {
            throw FileDownloadError.transport(
                "auth_token_unavailable: \(error.localizedDescription)"
            )
        }
        return request
    }

    private func performDownload(_ request: URLRequest) async throws -> (URL, URLResponse) {
        do {
            return try await self.session.downloadFile(for: request)
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch let urlError as URLError {
            self.logger.error(
                "URLSession error – code=\(urlError.code.rawValue, privacy: .public) reason=\(urlError.localizedDescription, privacy: .public)"
            )
            throw FileDownloadError.transport(urlError.localizedDescription)
        } catch {
            self.logger.error("Download transport error – \(error.localizedDescription, privacy: .public)")
            throw FileDownloadError.transport(error.localizedDescription)
        }
    }

    /// On non-2xx, log status + content-type + a 200-byte body snippet to
    /// the OS log so a developer can see PHP notices, JSON-error
    /// envelopes or HTML error pages directly. Then throw `httpError`.
    private func assertHTTPSuccess(_ response: URLResponse, tmp: URL) throws {
        guard let http = response as? HTTPURLResponse,
              (200 ..< 300).contains(http.statusCode) == false
        else { return }
        let contentType = http.value(forHTTPHeaderField: "Content-Type") ?? "<missing>"
        self.logger.error(
            "HTTP error – status=\(http.statusCode, privacy: .public) content-type=\(contentType, privacy: .public)"
        )
        Self.logBodySnippet(at: tmp, prefix: "HTTP error body", logger: self.logger)
        try? self.fileManager.removeItem(at: tmp)
        throw FileDownloadError.httpError(status: http.statusCode)
    }

    /// HTML-trap detection. When `/sendfile.php` is called without a valid
    /// session it 302-redirects to the login page; `URLSession` follows
    /// silently and would return 200 OK with HTML – which would land as
    /// `*.pdf` in the cache. Only triggers when the FileRef is **not**
    /// itself HTML (Stud.IP allows `text/html` FileRefs in theory).
    private func assertNotAuthRedirect(
        tmp: URL,
        response: URLResponse,
        fileRef: FileRef
    ) throws {
        guard Self.looksLikeAuthRedirectHtml(at: tmp, response: response, fileRef: fileRef) else {
            return
        }
        if let http = response as? HTTPURLResponse {
            let contentType = http.value(forHTTPHeaderField: "Content-Type") ?? "<missing>"
            let urlPath = http.url?.path ?? "?"
            self.logger.error(
                """
                HTML-Trap: status=\(http.statusCode, privacy: .public) \
                content-type=\(contentType, privacy: .public) url=\(urlPath, privacy: .private(mask: .hash))
                """
            )
        }
        Self.logBodySnippet(at: tmp, prefix: "HTML-Trap-Body", logger: self.logger)
        try? self.fileManager.removeItem(at: tmp)
        let mime = fileRef.mimeType
        self.logger.error(
            "Download returned HTML instead of the expected MIME type (\(mime, privacy: .public)) – probably an auth redirect"
        )
        throw FileDownloadError.notAuthenticated
    }

    /// Rejects a 200 whose body is not the file: an empty body for a file
    /// that has content, a JSON:API envelope (an error the server wrapped in
    /// a success status, or a body cut short) for a file that is not JSON, or
    /// fewer bytes than the response announced. The cache is only
    /// re-validated when the server `chdate` changes, so anything that got
    /// in would be served as the file until then.
    ///
    /// Deliberately not a comparison with `fileRef.filesize`: that comes from
    /// the last sync and is stale as soon as the file is replaced on the
    /// server, so a legitimate new version would be refused.
    private func assertCompleteBody(tmp: URL, response: URLResponse, fileRef: FileRef) throws {
        guard let reason = Self.incompleteBodyReason(at: tmp, response: response, fileRef: fileRef) else { return }
        self.logger.error("Download rejected – \(reason, privacy: .public)")
        try? self.fileManager.removeItem(at: tmp)
        throw FileDownloadError.transport(reason)
    }

    nonisolated static func incompleteBodyReason(at fileURL: URL, response: URLResponse, fileRef: FileRef) -> String? {
        let size = Int64((try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        if size == 0, fileRef.filesize > 0 {
            return "empty_body"
        }
        if response.expectedContentLength >= 0, size < response.expectedContentLength {
            return "short_body"
        }
        let contentType = ((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? "")
            .lowercased()
        if contentType.contains("application/vnd.api+json"), fileRef.mimeType.lowercased().contains("json") == false {
            return "jsonapi_envelope"
        }
        return nil
    }

    /// PHP warnings in front of the file (see ``ServerOutputPreamble``).
    /// When what follows them has exactly the file's size, it is the whole
    /// file and the warnings are cut off; otherwise `Content-Length` cut the
    /// file short and the body is refused.
    private func dropServerOutput(tmp: URL, fileRef: FileRef) throws {
        guard let length = Self.serverOutputLength(at: tmp, fileRef: fileRef) else { return }
        let size = Int64((try? tmp.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        if fileRef.filesize > 0, size - Int64(length) == fileRef.filesize {
            do {
                let body = try Data(contentsOf: tmp, options: .alwaysMapped)
                try body.subdata(in: length ..< body.count).write(to: tmp, options: .atomic)
                self.logger.notice("Download carried PHP warnings in front of the file – cut off")
                return
            } catch {
                try? self.fileManager.removeItem(at: tmp)
                throw FileDownloadError.localStorage(error.localizedDescription)
            }
        }
        self.logger.error("Download rejected – PHP warnings in front of an incomplete file")
        try? self.fileManager.removeItem(at: tmp)
        throw FileDownloadError.serverOutput
    }

    /// Length of the PHP warnings at the start of the file at `url`, or
    /// `nil` when it starts with the file itself.
    nonisolated static func serverOutputLength(at url: URL, fileRef: FileRef) -> Int? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: ServerOutputPreamble.scanLimit) else { return nil }
        return ServerOutputPreamble.length(in: head, mimeType: fileRef.mimeType)
    }

    /// Moves the temporary download into the org cache. The new entry is
    /// built next to the old one and takes its place only when it is
    /// complete, so a failure – a full device, for one – leaves the old copy
    /// readable and no half entry behind.
    ///
    /// A new version replaces the whole per-file-ref entry: a copy stored
    /// under the file's former name would otherwise linger next to it and
    /// count against the cache limit, and the old stamp must not outlive
    /// the copy it describes.
    ///
    /// Throws `CancellationError` and drops the download when the session
    /// of `epoch` ended meanwhile. Checked synchronously right before the
    /// move, so no suspension point lies in between.
    private func moveDownload(tmp: URL, fileRef: FileRef, epoch: SessionEpoch.Token) throws -> URL {
        guard self.sessionEpoch.isCurrent(epoch) else {
            try? self.fileManager.removeItem(at: tmp)
            throw CancellationError()
        }
        let destination = self.localPath(for: fileRef)
        let entryDir = destination.deletingLastPathComponent()
        let incoming = self.orgDirectory(for: fileRef.orgId)
            .appendingPathComponent(".incoming-\(UUID().uuidString)", isDirectory: true)
        do {
            try self.ensureDirectory(incoming)
            let file = incoming.appendingPathComponent(destination.lastPathComponent)
            try self.fileManager.moveItem(at: tmp, to: file)
            try self.setBackupExclusion(on: file)
            if self.fileManager.fileExists(atPath: entryDir.path) {
                _ = try self.fileManager.replaceItemAt(entryDir, withItemAt: incoming)
            } else {
                try self.fileManager.moveItem(at: incoming, to: entryDir)
            }
        } catch {
            try? self.fileManager.removeItem(at: tmp)
            try? self.fileManager.removeItem(at: incoming)
            throw FileDownloadError.localStorage(error.localizedDescription)
        }
        return destination
    }

    /// Logs the first 200 bytes of `url` as a single-line UTF-8 snippet
    /// under the given prefix. No-op if the file cannot be read.
    private static func logBodySnippet(at url: URL, prefix: String, logger: Logger) {
        guard
            let data = try? Data(contentsOf: url),
            let snippet = String(data: data.prefix(200), encoding: .utf8)
        else { return }
        let oneLine = snippet.replacingOccurrences(of: "\n", with: " ")
        logger.error("\(prefix, privacy: .public): \(oneLine, privacy: .private)")
    }

    /// Best-effort `markOpened` stamp on the FileRef. Errors are swallowed
    /// (debug logging) – the stamp is UI comfort, not a critical signal.
    /// No effect if no repository is injected.
    private func touchOpened(_ fileRef: FileRef) async {
        guard let fileRefRepository else { return }
        do {
            try await fileRefRepository.markOpened(id: fileRef.id, orgId: fileRef.orgId)
        } catch {
            self.logger.debug(
                "markOpened skipped – \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    /// `Files.downloaded` with a MIME-type bucket. **Never** filenames –
    /// the bucket mapper (``MatomoFileType/from(mimeType:)``) returns only
    /// a small allowlist. No effect if no telemetry client is injected.
    private func trackDownload(_ fileRef: FileRef) async {
        guard let matomoClient else { return }
        let bucket = MatomoFileType.from(mimeType: fileRef.mimeType)
        await matomoClient.track(.filesDownloaded(bucket))
    }

    /// Deletes all locally downloaded files of an org. Called on logout /
    /// GDPR data-deletion trigger.
    public func purgeCache(forOrgId orgId: String) throws {
        let orgDir = self.orgDirectory(for: orgId)
        guard self.fileManager.fileExists(atPath: orgDir.path) else { return }
        try self.fileManager.removeItem(at: orgDir)
    }

    /// Current size of the org cache in bytes (summed recursively).
    /// Public for tests + the settings display.
    public func cacheSize(forOrgId orgId: String) throws -> Int64 {
        let orgDir = self.orgDirectory(for: orgId)
        guard self.fileManager.fileExists(atPath: orgDir.path) else { return 0 }
        return try Self.calculateDirectorySize(at: orgDir, fileManager: self.fileManager)
    }

    /// LRU trim for the org cache. After each download (or on explicit
    /// call) evicts the oldest files – sorted by `contentAccessDate`
    /// (iOS marks it on read; QuickLook open triggers it). Stops as soon
    /// as the org cache is below `maxCacheSize`.
    ///
    /// **Idempotent + best-effort:** if the size is already below the
    /// limit, the function runs in O(N) (iteration without deletes).
    /// Errors deleting individual files are logged but not propagated –
    /// other files can still be cleaned up.
    public func trimCache(forOrgId orgId: String) throws {
        try self.trimCache(forOrgId: orgId, keeping: nil)
    }

    /// The trim after a download: the file just fetched stays even when it
    /// exceeds the limit on its own, because the caller is about to open it.
    private func trimCache(forOrgId orgId: String, keeping fileRefId: String?) throws {
        let orgDir = self.orgDirectory(for: orgId)
        guard self.fileManager.fileExists(atPath: orgDir.path) else { return }

        // Step 1 – collect all FileRefs (path, size, last access).
        let entries = try Self.collectCacheEntries(at: orgDir, fileManager: self.fileManager)
        let totalSize = entries.reduce(Int64(0)) { $0 + $1.size }

        guard totalSize > self.maxCacheSize else { return }

        // Step 2 – LRU-sorted (oldest access first), delete until below
        // the limit.
        let keptEntry = fileRefId.map { PathSanitizer.sanitizeName($0) }
        let sorted = entries
            .filter { $0.url.deletingLastPathComponent().lastPathComponent != keptEntry }
            .sorted { $0.lastAccess < $1.lastAccess }
        var remaining = totalSize
        for entry in sorted where remaining > self.maxCacheSize {
            do {
                try fileManager.removeItem(at: entry.url)
                remaining -= entry.size
                self.removeEntryLeftovers(of: entry.url, orgDir: orgDir)
                logger.debug(
                    "trimCache: deleted (size=\(entry.size, privacy: .public) bytes)"
                )
            } catch {
                logger.error(
                    "trimCache: delete failed – \(error.localizedDescription, privacy: .public)"
                )
            }
        }

        self.logger.info(
            "trimCache: org=\(orgId, privacy: .private(mask: .hash)) trimmed \(totalSize - remaining, privacy: .public) bytes (limit=\(self.maxCacheSize, privacy: .public))"
        )
    }

    /// After a trimmed file: drops its version stamp and the entry folder
    /// once nothing else is left in it. Best effort.
    private func removeEntryLeftovers(of file: URL, orgDir: URL) {
        let entryDir = file.deletingLastPathComponent()
        guard entryDir.standardizedFileURL != orgDir.standardizedFileURL else { return }
        try? self.fileManager.removeItem(at: entryDir.appendingPathComponent(Self.versionStampName))
        if (try? self.fileManager.contentsOfDirectory(atPath: entryDir.path))?.isEmpty == true {
            try? self.fileManager.removeItem(at: entryDir)
        }
    }

    /// Cache entry for LRU sorting. `nonisolated` so the static helper
    /// `collectCacheEntries(...)` can supply it without an actor hop.
    private struct CacheEntry {
        let url: URL
        let size: Int64
        let lastAccess: Date
    }

    private nonisolated static func collectCacheEntries(
        at orgDir: URL,
        fileManager: FileManager
    ) throws -> [CacheEntry] {
        let resourceKeys: [URLResourceKey] = [
            .isRegularFileKey,
            .fileSizeKey,
            .contentAccessDateKey,
            .contentModificationDateKey
        ]
        guard let enumerator = fileManager.enumerator(
            at: orgDir,
            includingPropertiesForKeys: resourceKeys,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var entries: [CacheEntry] = []
        for case let url as URL in enumerator {
            let resources = try url.resourceValues(forKeys: Set(resourceKeys))
            guard resources.isRegularFile == true else { continue }
            let size = Int64(resources.fileSize ?? 0)
            // `contentAccessDate` is set by iOS on read;
            // fall back to `contentModificationDate` (mtime) for files
            // that have never been opened.
            let lastAccess = resources.contentAccessDate
                ?? resources.contentModificationDate
                ?? .distantPast
            entries.append(CacheEntry(url: url, size: size, lastAccess: lastAccess))
        }
        return entries
    }

    private nonisolated static func calculateDirectorySize(
        at dir: URL,
        fileManager: FileManager
    ) throws -> Int64 {
        let entries = try collectCacheEntries(at: dir, fileManager: fileManager)
        return entries.reduce(Int64(0)) { $0 + $1.size }
    }

    // MARK: - Path logic

    /// Constructs the local path of a file. Convention:
    /// `<baseDir>/<orgId>/<fileRefId>/<sanitizedName>`.
    ///
    /// A subfolder per file-ref ID guarantees uniqueness on name
    /// collisions between different FileRefs **and** gives the
    /// filesystem a clean filename without an `<id>__` prefix –
    /// important because iOS's `LPFileMetadataProviderSpecialization`
    /// and `QLPreviewController` make `getxattr` fail with `EINVAL`
    /// on an `<id>__<name>` filename, which keeps QuickLook
    /// in cover mode.
    public nonisolated func localPath(for fileRef: FileRef) -> URL {
        // Sanitise the server-supplied id too (not just name): a malformed id
        // with path separators would otherwise escape the per-org cache dir.
        self.entryDirectory(forFileRefId: fileRef.id, orgId: fileRef.orgId)
            // `name` is sanitised by the memberwise init, but a decoded
            // FileRef skips that init – sanitise at the filesystem edge.
            .appendingPathComponent(PathSanitizer.sanitizeName(fileRef.name))
    }

    /// `<baseDir>/<orgId>/<fileRefId>/` – the entry holding one FileRef's
    /// copy and its version stamp; shared by the path logic and `evict`.
    nonisolated func entryDirectory(forFileRefId id: String, orgId: String) -> URL {
        self.orgDirectory(for: orgId).appendingPathComponent(PathSanitizer.sanitizeName(id), isDirectory: true)
    }

    /// `<baseDir>/<orgId>/`, with the org id sanitised like every other path
    /// component: every entry point – download, purge, trim, size – has to
    /// agree on the directory, and none may be steered outside `baseDir`
    /// (an org id such as `../..` would make the purge delete far more
    /// than the org's cache).
    nonisolated func orgDirectory(for orgId: String) -> URL {
        self.baseDir.appendingPathComponent(PathSanitizer.sanitizeName(orgId), isDirectory: true)
    }

    /// Heuristic for the HTML trap: returns `true` when the downloaded
    /// bytes look like an HTML page **although** the FileRef advertised
    /// a non-HTML MIME type. In that case the server has redirected us
    /// to the login page – we do not want to cache that as file content.
    ///
    /// Recognizes two markers:
    ///   1. `Content-Type: text/html` in the HTTP response (if present).
    ///   2. First 256 bytes of the downloaded file begin with
    ///      `<!doctype html`, `<html`, `<HTML`, or similar.
    nonisolated static func looksLikeAuthRedirectHtml(
        at fileURL: URL,
        response: URLResponse,
        fileRef: FileRef
    ) -> Bool {
        // If the FileRef itself is HTML (rare but legal), HTML content
        // is correct – not an auth-redirect symptom.
        if fileRef.mimeType.lowercased().contains("html") {
            return false
        }

        // 1) Content-Type sniff from the HTTP response.
        if let http = response as? HTTPURLResponse {
            let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "")
                .lowercased()
            if contentType.contains("text/html") {
                return true
            }
        }

        // 2) Magic-byte sniff of the first 256 bytes (whitespace-tolerant).
        guard
            let handle = try? FileHandle(forReadingFrom: fileURL),
            let data = try? handle.read(upToCount: 256)
        else {
            return false
        }
        try? handle.close()

        // ASCII decode is OK – HTML always begins with ASCII tags.
        guard let head = String(data: data, encoding: .ascii) else {
            return false
        }
        let trimmed = head.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.hasPrefix("<!doctype html")
            || trimmed.hasPrefix("<html")
            || trimmed.hasPrefix("<head")
    }

    private func ensureDirectory(_ url: URL) throws {
        if !self.fileManager.fileExists(atPath: url.path) {
            try self.fileManager.createDirectory(
                at: url,
                withIntermediateDirectories: true
            )
            try self.setBackupExclusion(on: url)
        }
    }

    private func setBackupExclusion(on path: URL) throws {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutable = path
        try mutable.setResourceValues(values)
    }

    // MARK: - Defaults

    private static func defaultBaseDir(fileManager: FileManager) -> URL {
        let support = (try? fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? fileManager.temporaryDirectory
        return support
            .appendingPathComponent("Offline", isDirectory: true)
            .appendingPathComponent("files", isDirectory: true)
    }
}
