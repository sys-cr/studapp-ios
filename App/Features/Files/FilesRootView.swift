//
//  FilesRootView.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tab root for files.
//
//  Flow:
//    1. Root view shows the list of the current user's courses
//       (same data path as the courses tab – we borrow the app's
//       ``CoursesViewModel``).
//    2. Tap a course → push ``FolderTreeView`` with the top-level
//       folders of that course.
//    3. Tap a folder → push the next ``FolderTreeView`` level.
//    4. Tap a FileRef → the sheet opens **immediately** with
//       ``FilePreviewSheet`` (loading spinner with file name +
//       size). The sheet starts the download internally; once
//       finished, ``QuickLookPreview`` renders (trampoline pattern).
//       On Done in QuickLook → the sheet closes automatically.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct FilesRootView: View {
    let dependencies: AppDependencies
    @Bindable var viewModel: AllFilesByCourseViewModel
    @Binding var path: [FilesNavTarget]

    /// Resolves a tapped file into the preview sheet. The sheet opens
    /// immediately and runs the download itself (`FilePreviewSheet`).
    @State private var filePreview: FilePreviewResolver

    @State private var uploads: FolderUploads

    init(
        dependencies: AppDependencies,
        viewModel: AllFilesByCourseViewModel,
        path: Binding<[FilesNavTarget]>
    ) {
        self.dependencies = dependencies
        self.viewModel = viewModel
        self._path = path
        self._uploads = State(initialValue: FolderUploads(service: dependencies.fileUploadService))
        self._filePreview = State(initialValue: FilePreviewResolver(
            sessionStateRepository: dependencies.sessionStateRepository
        ))
    }

    var body: some View {
        NavigationStack(path: self.$path) {
            AllFilesByCourseView(
                viewModel: self.viewModel,
                onSelectFile: self.filePreview.open(_:),
                onSelectCourse: { courseId, courseTitle in
                    self.path.append(.courseRoot(courseId: courseId, courseTitle: courseTitle))
                },
                onSelectPersonal: { userId, displayName in
                    self.path.append(.userRoot(userId: userId, displayName: displayName))
                }
            )
            .navigationDestination(for: FilesNavTarget.self) { target in
                let (source, title) = Self.sourceAndTitle(for: target)
                FolderTreeScreen(
                    source: source,
                    dependencies: self.dependencies,
                    uploads: self.uploads,
                    navigationTitle: title,
                    onSelectFolder: { folder in
                        self.path.append(.subfolder(folderId: folder.id, folderName: folder.displayName))
                    },
                    onSelectFile: self.filePreview.open(_:)
                )
            }
            .studAppMainNavBar(title: "tab.files.title")
        }
        .folderUploadPresentation(self.uploads)
        .task {
            await self.dependencies.matomoClient.track(.filesListViewed)
        }
        .filePreviewPresentation(
            self.filePreview,
            downloadService: self.dependencies.fileDownloadService
        )
    }

    private static func sourceAndTitle(for target: FilesNavTarget) -> (FolderSource, String) {
        switch target {
        case let .courseRoot(courseId, courseTitle):
            (.courseRoot(courseId: courseId), courseTitle)
        case let .subfolder(folderId, folderName):
            (.subfolder(folderId: folderId), folderName)
        case let .userRoot(userId, displayName):
            (.userRoot(userId: userId), displayName)
        }
    }
}
