//
//  FilesTab.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Lazy-init wrapper for the files tab. Hosts the full-list root
//  (`AllFilesByCourseView`) instead of a course list.
//

import StudIpUI
import SwiftUI

struct FilesTab: View {
    let dependencies: AppDependencies

    /// Dedicated navigation path for the files stack.
    @Binding var path: [FilesNavTarget]

    /// Lazy VM of the files tab. Holds the list of all available
    /// files (in the current semester, clustered per course) and
    /// the user profile state for the "my files" card.
    @State private var filesVM: AllFilesByCourseViewModel?

    var body: some View {
        Group {
            if let filesVM {
                FilesRootView(
                    dependencies: self.dependencies,
                    viewModel: filesVM,
                    path: self.$path
                )
            } else {
                Color(UIColor.systemBackground).ignoresSafeArea()
            }
        }
        .task {
            if self.filesVM == nil {
                self.filesVM = AllFilesByCourseViewModel(
                    fileRefRepository: self.dependencies.fileRefRepository,
                    folderRepository: self.dependencies.folderRepository,
                    courseRepository: self.dependencies.courseRepository,
                    semesterRepository: self.dependencies.semesterRepository,
                    userProfileRepository: self.dependencies.userProfileRepository,
                    sessionStateRepository: self.dependencies.sessionStateRepository,
                    jsonApiClientFactory: self.dependencies.jsonApiClientFactory,
                    // Sync path is centralized via FileRefSyncService.
                    fileRefSyncService: self.dependencies.fileRefSyncService
                )
            }
        }
    }
}
