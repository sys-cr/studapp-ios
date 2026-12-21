//
// Folder.swift
// StudIpCore / Domain
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Domain type for Stud.IP folders.
//
// Tenant-isolated via `orgId`. `name` is routed through PathSanitizer
// during mapping.
//

import Foundation

/// A Stud.IP folder (files directory).
public struct Folder: Hashable, Sendable, Codable, Identifiable {
    /// JSON:API `id`. Unique within the institution.
    public let id: String

    /// Institution slug (tenant isolation).
    public let orgId: String

    /// Foreign key to the parent folder. `nil` for the root folder of a
    /// course / user / institute.
    public let parentId: String?

    /// Foreign key to the "range" container. With `rangeType == "courses"`
    /// = course ID; with `users` = user ID; with `institutes` = institute ID.
    public let rangeId: String?

    /// Range type (see rangeId). We forward the raw value and do the
    /// interpretation in the UI layer (course order vs. personal order
    /// vs. institute order).
    public let rangeType: String?

    /// Folder type from Stud.IP (`"RootFolder"`, `"StandardFolder"`,
    /// `"HomeworkFolder"`, …).
    public let folderType: String

    /// Path-traversal-safe display/filesystem name (see
    /// PathSanitizer/sanitizeName(_:)).
    public let name: String

    /// Optional description, plain text.
    public let description: String

    /// Server authority: may the signed-in user see the contents?
    /// The UI hides when `false`.
    public let isReadable: Bool

    /// Server authority: may the user upload into this folder?
    public let isWritable: Bool

    /// Server hint: is the folder empty (no sub-folders + no FileRefs).
    /// Saves a sub-fetch when `true`.
    public let isEmpty: Bool

    /// Stud.IP creation timestamp.
    public let mkdate: Date
    /// Stud.IP modification timestamp.
    public let chdate: Date

    /// Creates a folder.
    public init(
        id: String,
        orgId: String,
        parentId: String? = nil,
        rangeId: String? = nil,
        rangeType: String? = nil,
        folderType: String,
        name: String,
        description: String = "",
        isReadable: Bool = true,
        isWritable: Bool = false,
        isEmpty: Bool = false,
        mkdate: Date,
        chdate: Date
    ) {
        self.id = id
        self.orgId = orgId
        self.parentId = parentId
        self.rangeId = rangeId
        self.rangeType = rangeType
        self.folderType = folderType
        self.name = PathSanitizer.sanitizeName(name)
        self.description = description
        self.isReadable = isReadable
        self.isWritable = isWritable
        self.isEmpty = isEmpty
        self.mkdate = mkdate
        self.chdate = chdate
    }

    // MARK: - Display

    /// Display-ready folder name. Stud.IP frequently labels the root
    /// folder of a course with the course's full composite title
    /// (`"<Type>: <Course-Code> <Name>"`); after running through
    /// ``EventTitleCleaner/clean(_:)`` the internal course code drops
    /// out, mirroring what every other UI surface already does for
    /// course titles (`Course.displayTitle`).
    ///
    /// Sub-folders ("01_Organisatorisches", "Aufgaben"…) don't match
    /// the cleaner's pattern and pass through unchanged, so this
    /// stays safe to call on every `Folder`. Persistence + JSON:API
    /// roundtrips keep using `name`.
    public var displayName: String {
        EventTitleCleaner.clean(self.name)
    }

    // MARK: - Convenience

    /// `true` if the folder is a root folder (no parent set).
    public var isRoot: Bool {
        self.parentId == nil
    }

    /// `true` if the folder belongs to a course.
    public var belongsToCourse: Bool {
        self.rangeType == "courses"
    }
}

// MARK: - Mapping from JSON:API

public extension Folder {
    /// Builds a Folder from the JSON:API resource type.
    /// `name` is filtered by PathSanitizer.
    static func from(
        resource: FolderResource,
        orgId: String
    ) -> Folder {
        Folder(
            id: resource.id,
            orgId: orgId,
            parentId: resource.parentId,
            rangeId: resource.rangeId,
            rangeType: resource.rangeType,
            folderType: resource.folderType,
            name: resource.name,
            description: resource.description ?? "",
            isReadable: resource.isReadable,
            isWritable: resource.isWritable,
            isEmpty: resource.isEmpty,
            mkdate: resource.mkdate,
            chdate: resource.chdate
        )
    }
}
