//
//  FileProviderItem.swift
//  StudIpPlatform / FileProvider
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Maps Stud.IP courses, folders and file references onto read-only
//  `NSFileProviderItem`s. Names from the server are sanitized before they
//  become file names.
//

import FileProvider
import Foundation
import StudIpCore
import UniformTypeIdentifiers

/// An immutable, read-only item of the app's File Provider domain.
public final class FileProviderItem: NSObject, NSFileProviderItem, @unchecked Sendable {
    /// Stable identifier, see ``FileProviderNode``.
    public let itemIdentifier: NSFileProviderItemIdentifier
    /// The containing item.
    public let parentItemIdentifier: NSFileProviderItemIdentifier
    /// Sanitized display and file name.
    public let filename: String
    /// `.folder` for containers, the file's type otherwise.
    public let contentType: UTType
    /// Reading only; containers may additionally be enumerated.
    public let capabilities: NSFileProviderItemCapabilities
    /// Changes whenever the server reports a newer version of the item.
    public let itemVersion: NSFileProviderItemVersion
    /// Size in bytes for files, `nil` for containers.
    public let documentSize: NSNumber?
    /// Server creation date, when known.
    public let creationDate: Date?
    /// Server modification date, when known.
    public let contentModificationDate: Date?

    private init(
        node: FileProviderNode,
        parent: FileProviderNode,
        filename: String,
        contentType: UTType,
        version: String,
        size: Int64? = nil,
        created: Date? = nil,
        modified: Date? = nil
    ) {
        self.itemIdentifier = node.identifier
        self.parentItemIdentifier = parent.identifier
        self.filename = filename
        self.contentType = contentType
        self.capabilities = contentType == .folder
            ? [.allowsReading, .allowsContentEnumerating]
            : [.allowsReading]
        let versionData = Data(version.utf8)
        self.itemVersion = NSFileProviderItemVersion(
            contentVersion: versionData,
            metadataVersion: Data((version + "|" + filename).utf8)
        )
        self.documentSize = size.map { NSNumber(value: $0) }
        self.creationDate = created
        self.contentModificationDate = modified
        super.init()
    }

    // MARK: - Factories

    /// The domain root. Its name is the domain's display name.
    public static func root(displayName: String) -> FileProviderItem {
        FileProviderItem(node: .root, parent: .root, filename: displayName, contentType: .folder, version: "root")
    }

    /// A course as a folder directly below the root, named by its cleaned title.
    public static func course(_ resource: CourseResource) -> FileProviderItem {
        let name = PathSanitizer.sanitizeName(EventTitleCleaner.clean(resource.title))
        return FileProviderItem(
            node: .course(resource.id),
            parent: .root,
            filename: name,
            contentType: .folder,
            version: "course"
        )
    }

    /// A Stud.IP folder inside `parent`.
    public static func folder(_ resource: FolderResource, parent: FileProviderNode) -> FileProviderItem {
        FileProviderItem(
            node: .folder(resource.id),
            parent: parent,
            filename: PathSanitizer.sanitizeName(resource.name),
            contentType: .folder,
            version: self.version(resource.chdate),
            created: resource.mkdate,
            modified: resource.chdate
        )
    }

    /// A file reference inside `parent`.
    public static func file(_ resource: FileRefResource, parent: FileProviderNode) -> FileProviderItem {
        let name = PathSanitizer.sanitizeName(resource.name)
        return FileProviderItem(
            node: .file(resource.id),
            parent: parent,
            filename: name,
            contentType: Self.contentType(mimeType: resource.mimeType, filename: name),
            version: Self.version(resource.chdate) + "|\(resource.filesize)",
            size: resource.filesize,
            created: resource.mkdate,
            modified: resource.chdate
        )
    }

    // MARK: - Helpers

    private static func version(_ date: Date) -> String {
        String(Int64(date.timeIntervalSince1970))
    }

    /// The declared MIME type when the system knows it, the file extension
    /// otherwise, plain data as the last resort.
    static func contentType(mimeType: String, filename: String) -> UTType {
        if let type = UTType(mimeType: mimeType), type.isDeclared {
            return type
        }
        let ext = (filename as NSString).pathExtension
        if ext.isEmpty == false, let type = UTType(filenameExtension: ext), type.isDeclared {
            return type
        }
        return .data
    }
}
