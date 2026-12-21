//
//  FileProviderNode.swift
//  StudIpPlatform / FileProvider
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Stable, opaque item identifiers for the Files-app integration. An
//  identifier carries only the kind of item and its Stud.IP id – never a
//  name – so the system's item database holds no personal data.
//

import FileProvider
import Foundation

/// One position in the tree the Files app shows: the root (the user's
/// courses), a course, a folder inside a course, or a file.
///
/// A course's Stud.IP root folder is not a node of its own – its content is
/// shown directly inside the course.
public enum FileProviderNode: Hashable, Sendable {
    /// The domain's root container, listing the courses.
    case root
    /// The system's working set. Stays empty: nothing is tracked offline.
    case workingSet
    /// A course, shown as a folder.
    case course(String)
    /// A Stud.IP folder below a course's root folder.
    case folder(String)
    /// A Stud.IP file reference.
    case file(String)

    private static let maxIdLength = 64
    private static let allowedIdCharacters = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-"
    )

    /// Parses a system identifier. Returns `nil` for anything that did not
    /// originate here – including ids that could change the route they are
    /// placed into (`/`, `..`, `?`, percent escapes).
    public init?(_ identifier: NSFileProviderItemIdentifier) {
        if identifier == .rootContainer {
            self = .root
            return
        }
        if identifier == .workingSet {
            self = .workingSet
            return
        }
        let parts = identifier.rawValue.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, Self.isValidId(parts[1]) else { return nil }
        switch parts[0] {
        case "course": self = .course(parts[1])
        case "folder": self = .folder(parts[1])
        case "file": self = .file(parts[1])
        default: return nil
        }
    }

    /// The identifier handed to the system.
    public var identifier: NSFileProviderItemIdentifier {
        switch self {
        case .root: .rootContainer
        case .workingSet: .workingSet
        case let .course(id): NSFileProviderItemIdentifier("course:\(id)")
        case let .folder(id): NSFileProviderItemIdentifier("folder:\(id)")
        case let .file(id): NSFileProviderItemIdentifier("file:\(id)")
        }
    }

    private static func isValidId(_ id: String) -> Bool {
        guard id.isEmpty == false, id.count <= self.maxIdLength else { return false }
        return id.unicodeScalars.allSatisfy(self.allowedIdCharacters.contains)
    }
}
