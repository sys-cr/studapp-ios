//
//  FilesNavTarget.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Push destinations on the files NavigationStack.
//

import Foundation

/// Push destinations on the files NavigationStack.
///
/// `Hashable` for `NavigationStack(path:)`. Extensible for future
/// push paths (e.g. `.fileDetail(fileRefId)` from Spotlight indexing).
enum FilesNavTarget: Hashable {
    /// Course root: the user tapped a course in the file list.
    /// ``FolderTreeView`` loads the top-level folders + FileRefs of
    /// that course.
    case courseRoot(courseId: String, courseTitle: String)

    /// Subfolder drill-down: the user tapped a folder. The view
    /// loads its subfolders + FileRefs.
    case subfolder(folderId: String, folderName: String)

    /// Personal user root (Stud.IP `users/{id}/folders`). Invoked by
    /// the "my files" entry in ``FilesRootView``.
    case userRoot(userId: String, displayName: String)
}
