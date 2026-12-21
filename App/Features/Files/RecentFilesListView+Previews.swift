//
//  RecentFilesListView+Previews.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  SwiftUI `#Preview` scenarios for ``RecentFilesListView``. Kept in a
//  separate file so the main view file stays under the 500-line limit.
//
//  Gated by `#if DEBUG` for consistency with the other preview files in
//  this target. The `#Preview` macro bodies are already debug-only via
//  macro expansion; this wrapper makes that explicit at the file level.
//

#if DEBUG

    import Foundation
    import StudIpCore
    import SwiftUI

    #Preview("List – Opened") {
        let now = Date()
        var files: [FileRef] = []
        for i in 1 ... 5 {
            let openedAt = now.addingTimeInterval(TimeInterval(-3_600 * i))
            let createdAt = now.addingTimeInterval(TimeInterval(-86_400 * i))
            let size = Int64(100_000 * i)
            files.append(FileRef(
                id: "f-\(i)",
                orgId: "nord",
                folderId: "fo-1",
                name: "Datei-\(i).pdf",
                filesize: size,
                mimeType: "application/pdf",
                isDownloadable: true,
                lastOpenedAt: openedAt,
                mkdate: createdAt,
                chdate: now
            ))
        }
        let vm = RecentFilesListViewModel(
            section: .opened,
            loadedFiles: files
        )
        return NavigationStack {
            RecentFilesListView(
                viewModel: vm,
                section: .opened,
                onSelectFile: { _ in }
            )
        }
    }

    #Preview("List – Empty") {
        let vm = RecentFilesListViewModel(
            section: .uploadedByMe,
            loadedFiles: []
        )
        return NavigationStack {
            RecentFilesListView(
                viewModel: vm,
                section: .uploadedByMe,
                onSelectFile: { _ in }
            )
        }
    }

#endif
