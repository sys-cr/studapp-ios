//
// FileRef.swift
// StudIpCore / Domain
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Domain type for Stud.IP file references.
//
// Tenant-isolated via `orgId`. `name` is routed through PathSanitizer
// during mapping.
//
// Security: the `downloadUrl` must **never** appear in logs – it can
// contain pre-signed tokens. The `JsonApiClient` logs URLs only with
// `privacy: .public` for the path (no query) – the download URL comes
// in the JSON body, not in the log path.
//

import Foundation

/// File reference in the Stud.IP file system.
///
/// A FileRef is a **reference** to the actual file blob – the same blob
/// can be referenced by multiple FileRefs (e.g. when a lecturer attaches
/// the same file to several courses).
public struct FileRef: Hashable, Sendable, Codable, Identifiable {
    /// JSON:API `id`. Unique within the institution.
    public let id: String

    /// Institution slug (tenant isolation).
    public let orgId: String

    /// Foreign key to the folder containing this FileRef.
    public let folderId: String

    /// Path-traversal-safe display/filesystem name (see
    /// PathSanitizer/sanitizeName(_:)).
    public let name: String

    /// Optional description, plain text.
    public let description: String

    /// Size in bytes.
    public let filesize: Int64

    /// MIME type (e.g. `"application/pdf"`).
    public let mimeType: String

    /// Server authority: may the user read the file?
    public let isReadable: Bool

    /// Server authority: may the user download the file?
    /// `false` disables the download button in the UI.
    public let isDownloadable: Bool

    /// Pre-signed/absolute URL to the file content (Stud.IP's `meta.download-url`).
    /// `nil` for non-downloadable files. May differ per request –
    /// **never** write to logs.
    public let downloadUrl: String?

    /// Stud.IP `relationships.owner.data.id` – user ID this FileRef is
    /// assigned to (e.g. the uploader). `nil` for older records persisted
    /// without an owner relation, or when the server does not deliver the
    /// relation. Evaluated for the "Uploaded by me" section in the
    /// recent-files overview.
    public let ownerId: String?

    /// Locally maintained timestamp: when the FileRef was last opened by
    /// the user (download success via FileDownloadService). Not a server
    /// field – pure UI tracking for the "Recently opened" section in the
    /// recent-files overview. `nil` if never opened.
    public let lastOpenedAt: Date?

    /// Stud.IP creation timestamp.
    public let mkdate: Date
    /// Stud.IP modification timestamp.
    public let chdate: Date

    /// Creates a file reference.
    public init(
        id: String,
        orgId: String,
        folderId: String,
        name: String,
        description: String = "",
        filesize: Int64 = 0,
        mimeType: String = "application/octet-stream",
        isReadable: Bool = true,
        isDownloadable: Bool = true,
        downloadUrl: String? = nil,
        ownerId: String? = nil,
        lastOpenedAt: Date? = nil,
        mkdate: Date,
        chdate: Date
    ) {
        self.id = id
        self.orgId = orgId
        self.folderId = folderId
        self.name = PathSanitizer.sanitizeName(name)
        self.description = description
        self.filesize = filesize
        self.mimeType = mimeType
        self.isReadable = isReadable
        self.isDownloadable = isDownloadable
        self.downloadUrl = downloadUrl
        self.ownerId = ownerId
        self.lastOpenedAt = lastOpenedAt
        self.mkdate = mkdate
        self.chdate = chdate
    }
}

// MARK: - Mapping from JSON:API

public extension FileRef {
    /// Builds a FileRef from the JSON:API resource type.
    ///
    /// - Parameters:
    /// - resource: Server resource.
    /// - orgId: Tenant key.
    /// - folderId: Path-context override for `folderId` (e.g. when the
    /// caller fetches via `folders/{id}/file-refs`). On `nil`,
    /// `resource.parentId` is used.
    static func from(
        resource: FileRefResource,
        orgId: String,
        folderId: String? = nil
    ) -> FileRef? {
        guard let parentId = folderId ?? resource.parentId else {
            // A FileRef without folder binding is invalid in the Stud.IP
            // model – server schema drift; we drop the record instead of
            // persisting a broken foreign key.
            return nil
        }
        return FileRef(
            id: resource.id,
            orgId: orgId,
            folderId: parentId,
            name: resource.name,
            description: resource.description ?? "",
            filesize: resource.filesize,
            mimeType: resource.mimeType,
            isReadable: resource.isReadable ?? false,
            isDownloadable: resource.isDownloadable ?? false,
            downloadUrl: resource.downloadUrl,
            ownerId: resource.ownerId,
            lastOpenedAt: nil,
            mkdate: resource.mkdate,
            chdate: resource.chdate
        )
    }
}
