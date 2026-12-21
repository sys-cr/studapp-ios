//
// FolderResource.swift
// StudIpCore / JsonApi / Resources
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// JSON:API type `folders`, incoming representation.
//
// Source: `GET /courses/{id}/folders`, `GET /folders/{id}/folders`
// (see `JsonApi/Schemas/Folder.php`). Auth-required.
//

import Foundation

/// Incoming JSON:API resource for Stud.IP folders (`type = "folders"`).
///
/// Stud.IP's schema (`JsonApi/Schemas/Folder.php`) emits kebab-case
/// keys (`folder-type`, `is-readable`, …); we map them through
/// explicit CodingKeys.
public struct FolderResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "folders"

    /// Stud.IP folder ID.
    public let id: String

    /// Stud.IP `attributes.folder-type` – e.g. `"RootFolder"`,
    /// `"StandardFolder"`, `"HomeworkFolder"`. We forward the raw value;
    /// UI-specific handling (icon, label) lives in the view layer.
    public let folderType: String

    /// Stud.IP `attributes.name` – folder name. **Raw** string – the
    /// domain mapper sanitizes path-traversal sequences here.
    public let name: String

    /// Stud.IP `attributes.description` – optional folder description.
    /// Plain text (Stud.IP does not render HTML here – unlike news/events).
    public let description: String?

    /// Stud.IP `attributes.is-readable` – server authority.
    /// `false` = the user may not see the contents → the UI must hide
    /// the folder or show it with a "locked" badge.
    public let isReadable: Bool

    /// Stud.IP `attributes.is-writable` – `true` = upload allowed.
    public let isWritable: Bool

    /// Stud.IP `attributes.is-empty` – pre-computed hint whether
    /// sub-folders + FileRefs are empty. Saves a sub-fetch when `true`.
    public let isEmpty: Bool

    /// Stud.IP `attributes.mkdate` – creation timestamp.
    public let mkdate: Date
    /// Stud.IP `attributes.chdate` – modification timestamp.
    public let chdate: Date

    /// Stud.IP `relationships.parent.data.id` – ID of the parent folder.
    /// `nil` if this folder is a root folder of a course / user /
    /// institute.
    public let parentId: String?

    /// Stud.IP `relationships.range.data.id` – ID of the "range" (owner
    /// container): for course folders the course ID, for personal folders
    /// the user ID.
    public let rangeId: String?

    /// Stud.IP `relationships.range.data.type` – `courses`, `users`,
    /// `institutes`. Determines which range type interprets the ID.
    public let rangeType: String?

    /// Creates a folder resource from decoded values.
    public init(
        id: String,
        folderType: String,
        name: String,
        description: String? = nil,
        isReadable: Bool = true,
        isWritable: Bool = false,
        isEmpty: Bool = false,
        mkdate: Date,
        chdate: Date,
        parentId: String? = nil,
        rangeId: String? = nil,
        rangeType: String? = nil
    ) {
        self.id = id
        self.folderType = folderType
        self.name = name
        self.description = description
        self.isReadable = isReadable
        self.isWritable = isWritable
        self.isEmpty = isEmpty
        self.mkdate = mkdate
        self.chdate = chdate
        self.parentId = parentId
        self.rangeId = rangeId
        self.rangeType = rangeType
    }

    enum CodingKeys: String, CodingKey {
        case id
        case folderType = "folder-type"
        case name
        case description
        case isReadable = "is-readable"
        case isWritable = "is-writable"
        case isEmpty = "is-empty"
        case mkdate
        case chdate
        case parentId = "parent-id"
        case rangeId = "range-id"
        case rangeType = "range-type"
    }
}
