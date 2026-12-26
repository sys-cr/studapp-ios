//
//  FileUploadService.swift
//  StudIpCore / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  File upload via JSON:API.
//
//  Responsibilities:
//    - **Defense-in-depth validation** before the server roundtrip:
//      server authority (`folder.isWritable`), MIME allowlist
//      (``AllowedMimeTypes``), filename sanitization
//      (``PathSanitizer``), and a file-size limit (50 MB, guards
//      against accidental huge uploads).
//    - Multipart POST against `POST /folders/{id}/file-refs` via the
//      `JsonApiClient.upload(...)` path.
//    - Map the response `FileRefResource` to ``FileRef`` (domain),
//      upsert locally, return to the UI.
//    - Optional Matomo telemetry (`Files.uploaded` with a MIME bucket,
//      never filenames).
//
//  Intentionally NOT in this stage:
//    - Background `URLSession` with resume on app background.
//    - Real-time progress via `URLSessionTaskDelegate.didSendBodyData`.
//      The current UI shows an indeterminate spinner because the
//      upload call lives inside an `await`; cancel works via
//      task cancellation (URLSession aborts the upload with
//      `URLError.cancelled`).
//    - Streaming upload (`fromFile:`); we load into memory, the limit
//      covers that.
//

import Foundation
#if canImport(OSLog)
    import OSLog
#endif
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Validates and uploads a file into a Stud.IP folder, then caches the created file reference.
public actor FileUploadService {
    /// Error types of the upload path. Equatable so tests can assert
    /// strictly (analogous to ``FileDownloadError``).
    public enum UploadError: Error, Equatable, LocalizedError, Sendable {
        case folderNotWritable
        case mimeTypeNotAllowed(String)
        case fileTooLarge(bytes: Int64, limit: Int64)
        case fileNotReadable(String)
        case decodeFailed(String)
        case transport(String)
        case server(JsonApiError)

        /// Non-localized diagnostic key for the error, suitable for logs.
        public var errorDescription: String? {
            switch self {
            case .folderNotWritable:
                "folder_not_writable"
            case let .mimeTypeNotAllowed(mime):
                "mime_type_not_allowed (\(mime))"
            case let .fileTooLarge(bytes, limit):
                "file_too_large (\(bytes) > \(limit))"
            case let .fileNotReadable(detail):
                "file_not_readable (\(detail))"
            case let .decodeFailed(detail):
                "decode_failed (\(detail))"
            case let .transport(detail):
                "transport (\(detail))"
            case let .server(error):
                "server (\(error))"
            }
        }
    }

    /// Current upload limit. 50 MB is generous for PDFs / Office
    /// documents and small images / audio – larger media files (lecture
    /// recordings) will arrive with streaming uploads.
    public static let defaultMaxFileSize: Int64 = 50 * 1_024 * 1_024

    private let clientProvider: @Sendable (_ orgId: String) async throws -> JsonApiClient
    private let fileRefRepository: (any FileRefRepository)?
    private let matomoClient: (any MatomoClient)?
    private let maxFileSize: Int64
    private let fileManager: FileManager
    /// Session generation; an upload finishing after a logout leaves no
    /// local row.
    private let sessionEpoch: SessionEpoch
    /// Uploads without an answer, with the files the folder held before.
    private var unanswered: [Attempt: Set<String>] = [:]
    private let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "files.upload"
    )

    /// - Parameters:
    ///   - clientProvider: Returns an authenticated ``JsonApiClient`` per
    ///     `orgId`. Production wiring in the app target wraps
    ///     `JsonApiClientFactory.make(forOrgId:)` in a closure (StudIpCore
    ///     does not import StudIpPlatform).
    ///   - fileRefRepository: Optional. Populated after a successful upload
    ///     with the created ``FileRef`` so the folder list shows it without
    ///     a re-fetch. Errors are logged but not propagated – the upload
    ///     reached the server.
    ///   - matomoClient: Optional telemetry client. Tracks `Files.uploaded`
    ///     with a MIME bucket (no filename).
    ///   - maxFileSize: Hard client limit. Default 50 MB.
    ///   - fileManager: Defaults to `.default`. Tests inject as needed.
    ///   - sessionEpoch: Session generation checked before the created file
    ///     is stored locally.
    public init(
        clientProvider: @escaping @Sendable (_ orgId: String) async throws -> JsonApiClient,
        fileRefRepository: (any FileRefRepository)? = nil,
        matomoClient: (any MatomoClient)? = nil,
        maxFileSize: Int64 = FileUploadService.defaultMaxFileSize,
        fileManager: FileManager = .default,
        sessionEpoch: SessionEpoch = .shared
    ) {
        self.clientProvider = clientProvider
        self.fileRefRepository = fileRefRepository
        self.matomoClient = matomoClient
        self.maxFileSize = maxFileSize
        self.fileManager = fileManager
        self.sessionEpoch = sessionEpoch
    }

    /// Upload a local file to a Stud.IP folder.
    ///
    /// - Parameters:
    ///   - fileURL: Local file URL (usually from `UIDocumentPickerViewController`).
    ///   - folder: Target folder. Server authority via ``Folder/isWritable``.
    ///   - filename: Optional – display name on the server. Default:
    ///     `fileURL.lastPathComponent`. Routed through
    ///     ``PathSanitizer/sanitizeName(_:)`` (no `..`, no `/`, no `\0`);
    ///     the ``JsonApiClient`` additionally checks for CRLF in the slug
    ///     header.
    ///   - mimeType: MIME type. Must be supplied by the caller (e.g. via
    ///     `URLResourceValues.contentType` from the document picker or
    ///     `UTType(filenameExtension:)`). Checked against
    ///     ``AllowedMimeTypes``.
    /// - Returns: The server-created ``FileRef``, already upserted locally.
    ///
    /// When the answer gets lost, the file may be in the folder nevertheless.
    /// The service then looks there, right away and before the same file goes
    /// out again, so nobody ends up with two copies.
    public func upload(
        fileURL: URL,
        to folder: Folder,
        filename: String? = nil,
        mimeType: String
    ) async throws -> FileRef {
        try Self.assertUploadable(folder: folder, mimeType: mimeType)
        try Self.assertFileSize(of: fileURL, limit: self.maxFileSize)
        let fileData = try Self.readFileBytes(fileURL, limit: self.maxFileSize)
        let safeName = PathSanitizer.sanitizeName(filename ?? fileURL.lastPathComponent)

        // Captured before the request: a sign-out while it runs must keep
        // the previous account's file out of the local store.
        let epoch = self.sessionEpoch.current
        let fileRef = try await self.uploadOnce(
            Attempt(orgId: folder.orgId, folderId: folder.id, name: safeName, size: Int64(fileData.count)),
            fileData: fileData,
            mimeType: mimeType,
            folder: folder
        )

        if self.sessionEpoch.isCurrent(epoch) {
            await self.upsertLocally(fileRef)
        }
        await self.trackUpload(mimeType: mimeType)
        return fileRef
    }

    /// What makes a second upload the repetition of a first one.
    private struct Attempt: Hashable {
        let orgId: String
        let folderId: String
        let name: String
        let size: Int64
    }

    private func uploadOnce(
        _ attempt: Attempt,
        fileData: Data,
        mimeType: String,
        folder: Folder
    ) async throws -> FileRef {
        if let known = self.unanswered[attempt], let arrived = await self.arrived(attempt, notIn: known) {
            self.unanswered[attempt] = nil
            return arrived
        }
        let listed = await (try? self.fileRefRepository?.forFolder(folder.id, orgId: folder.orgId)) ?? []
        let known = self.unanswered[attempt] ?? Set(listed.map(\.id))
        do {
            let document = try await self.performMultipartUpload(
                folder: folder, fileData: fileData, mimeType: mimeType, safeName: attempt.name
            )
            self.unanswered[attempt] = nil
            return try Self.decodeUploaded(document: document, folder: folder)
        } catch let error as UploadError where Self.leavesOutcomeOpen(error) {
            if let arrived = await self.arrived(attempt, notIn: known) {
                self.unanswered[attempt] = nil
                return arrived
            }
            self.unanswered[attempt] = known
            throw error
        }
    }

    /// Whether the server may have stored the file although `error` came back.
    private static func leavesOutcomeOpen(_ error: UploadError) -> Bool {
        switch error {
        case let .server(error): error.provesNothingHappened == false
        case .transport: true
        default: false
        }
    }

    /// The file `attempt` left in its folder, if the server lists one that was
    /// not there before.
    private func arrived(_ attempt: Attempt, notIn known: Set<String>) async -> FileRef? {
        guard let client = try? await self.clientProvider(attempt.orgId),
              let resources = try? await client.collectPages(
                  FileRefResource.self, at: "folders/\(attempt.folderId)/file-refs"
              )
        else { return nil }
        return resources
            .first { $0.name == attempt.name && $0.filesize == attempt.size && known.contains($0.id) == false }
            .flatMap { FileRef.from(resource: $0, orgId: attempt.orgId, folderId: attempt.folderId) }
    }

    /// Block writes the server would reject anyway (server authority).
    /// Hard error, no retry.
    private static func assertUploadable(folder: Folder, mimeType: String) throws {
        guard folder.isWritable else {
            throw UploadError.folderNotWritable
        }
        guard AllowedMimeTypes.isAllowed(mimeType) else {
            throw UploadError.mimeTypeNotAllowed(mimeType)
        }
    }

    /// Rejects oversized uploads before anything is read (defensive guard
    /// against accidental huge selections). Some file providers name no size;
    /// ``readFileBytes(_:limit:)`` counts then.
    private static func assertFileSize(of fileURL: URL, limit: Int64) throws {
        let size: Int
        do {
            size = try fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        } catch {
            throw UploadError.fileNotReadable(error.localizedDescription)
        }
        guard size <= limit else {
            throw UploadError.fileTooLarge(bytes: Int64(size), limit: limit)
        }
    }

    /// Reads file bytes into memory (streaming arrives later), one byte more
    /// than `limit` at most.
    static func readFileBytes(_ fileURL: URL, limit: Int64) throws -> Data {
        let data: Data
        do {
            let handle = try FileHandle(forReadingFrom: fileURL)
            defer { try? handle.close() }
            data = try handle.read(upToCount: Int(limit) + 1) ?? Data()
        } catch {
            throw UploadError.fileNotReadable(error.localizedDescription)
        }
        guard data.count <= limit else {
            throw UploadError.fileTooLarge(bytes: Int64(data.count), limit: limit)
        }
        return data
    }

    private func performMultipartUpload(
        folder: Folder,
        fileData: Data,
        mimeType: String,
        safeName: String
    ) async throws -> JsonApiDocument<FileRefResource> {
        let client = try await clientProvider(folder.orgId)
        let payload = MultipartUpload(
            fileData: fileData,
            mimeType: mimeType,
            filename: safeName
        )
        let path = "folders/\(folder.id)/file-refs"
        self.logger.debug("⬆︎ \(path, privacy: .private(mask: .hash)) [mime=\(mimeType, privacy: .public)]")
        do {
            return try await client.upload(
                FileRefResource.self,
                multipart: payload,
                at: path
            )
        } catch let error as JsonApiError {
            throw UploadError.server(error)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw UploadError.transport(error.localizedDescription)
        }
    }

    /// Decode response into a domain `FileRef`. The server returns a single
    /// resource; collections are unwrapped defensively (take the first entry
    /// rather than discarding the whole upload).
    private static func decodeUploaded(
        document: JsonApiDocument<FileRefResource>,
        folder: Folder
    ) throws -> FileRef {
        let resource: FileRefResource
        switch document.data {
        case let .single(single):
            resource = single
        case let .collection(arr):
            guard let first = arr.first else {
                throw UploadError.decodeFailed("Server returned an empty collection instead of a FileRef")
            }
            resource = first
        }
        guard
            let fileRef = FileRef.from(
                resource: resource,
                orgId: folder.orgId,
                folderId: folder.id
            )
        else {
            throw UploadError.decodeFailed("FileRef without a folder – server schema drift")
        }
        return fileRef
    }

    /// Best-effort local upsert so the folder list sees the new file
    /// immediately without a re-fetch. Failures are logged, not propagated.
    private func upsertLocally(_ fileRef: FileRef) async {
        guard let fileRefRepository else { return }
        do {
            try await fileRefRepository.upsert(fileRef)
        } catch {
            self.logger.error(
                "Upsert after upload failed: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    /// `Files.uploaded` with a MIME bucket. No effect if no telemetry
    /// client is injected. Uses the same bucket mapper as the download
    /// path (``MatomoFileType/from(mimeType:)``).
    private func trackUpload(mimeType: String) async {
        guard let matomoClient else { return }
        let bucket = MatomoFileType.from(mimeType: mimeType)
        await matomoClient.track(.filesUploaded(bucket))
    }
}
