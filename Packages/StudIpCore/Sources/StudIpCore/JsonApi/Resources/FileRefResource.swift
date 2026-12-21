//
// FileRefResource.swift
// StudIpCore / JsonApi / Resources
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// JSON:API type `file-refs`, incoming representation.
//
// Source: `GET /folders/{id}/file-refs` (see
// `JsonApi/Schemas/FileRef.php`). Auth-required.
//
// Note: the download link lives in the **`meta`** block, not in
// `attributes` (`getResourceMeta` in the server schema). The
// JsonApiClient decoder surfaces `meta` fields as `meta-<key>` – we
// pick them up here using `case downloadUrl = "meta-download-url"`
// as the coding key.
//

import Foundation

/// Incoming JSON:API resource for file references
/// (`type = "file-refs"`).
public struct FileRefResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "file-refs"

    /// Stud.IP file reference ID.
    public let id: String

    /// Stud.IP `attributes.name` – file name. **Raw** string – the
    /// domain mapper sanitizes path-traversal sequences (path-traversal
    /// protection in the File Provider and on download).
    public let name: String

    /// Stud.IP `attributes.description` – optional description. Plain text.
    public let description: String?

    /// Stud.IP `attributes.filesize` – size in bytes.
    public let filesize: Int64

    /// Stud.IP `attributes.mime-type` – MIME type (e.g.
    /// `"application/pdf"`).
    public let mimeType: String

    /// Stud.IP `attributes.downloads` – server counter of how often the
    /// file has been downloaded (informational only).
    public let downloads: Int

    /// Stud.IP `attributes.is-readable` – server authority.
    /// Only present when the associated `Folder` has a `FolderType`.
    /// Without folder-type context the server returns `nil` – we treat
    /// this defensively as `false`.
    public let isReadable: Bool?

    /// Stud.IP `attributes.is-downloadable` – server authority. `false`
    /// disables the download button in the UI.
    public let isDownloadable: Bool?

    /// Stud.IP `attributes.mkdate` – creation timestamp.
    public let mkdate: Date
    /// Stud.IP `attributes.chdate` – modification timestamp.
    public let chdate: Date

    /// Stud.IP `meta.download-url` – pre-signed/absolute URL to the file
    /// contents. Can vary per request (server token).
    /// `nil` for non-downloadable files (server authority).
    public let downloadUrl: String?

    /// Stud.IP `relationships.parent.data.id` – ID of the folder
    /// containing the FileRef.
    public let parentId: String?

    /// Stud.IP `relationships.owner.data.id` – ID of the user who owns
    /// the FileRef (e.g. uploader). `nil` if the server omits the relation
    /// or leaves it empty – handled defensively.
    public let ownerId: String?

    /// Creates a file reference resource from decoded values.
    public init(
        id: String,
        name: String,
        description: String? = nil,
        filesize: Int64 = 0,
        mimeType: String = "application/octet-stream",
        downloads: Int = 0,
        isReadable: Bool? = nil,
        isDownloadable: Bool? = nil,
        mkdate: Date,
        chdate: Date,
        downloadUrl: String? = nil,
        parentId: String? = nil,
        ownerId: String? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.filesize = filesize
        self.mimeType = mimeType
        self.downloads = downloads
        self.isReadable = isReadable
        self.isDownloadable = isDownloadable
        self.mkdate = mkdate
        self.chdate = chdate
        self.downloadUrl = downloadUrl
        self.parentId = parentId
        self.ownerId = ownerId
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case description
        case filesize
        case mimeType = "mime-type"
        case downloads
        case isReadable = "is-readable"
        case isDownloadable = "is-downloadable"
        case mkdate
        case chdate
        case downloadUrl = "meta-download-url"
        case parentId = "parent-id"
        case ownerId = "owner-id"
    }
}
