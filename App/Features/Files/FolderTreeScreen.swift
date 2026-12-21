//
//  FolderTreeScreen.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Push destination for one folder level. Owns its view model in
//  `@State` so a parent re-render does not recreate it and reload from
//  scratch. Used by the files tab and by the course detail file drill-down.
//

import StudIpCore
import SwiftUI

struct FolderTreeScreen: View {
    let navigationTitle: String
    let onSelectFolder: (Folder) -> Void
    let onSelectFile: (FileRef) -> Void

    @State private var viewModel: FolderTreeViewModel

    /// `allowsUpload` wires the upload service; without it the folder is
    /// browse-only.
    init(
        source: FolderSource,
        dependencies: AppDependencies,
        allowsUpload: Bool,
        navigationTitle: String,
        onSelectFolder: @escaping (Folder) -> Void,
        onSelectFile: @escaping (FileRef) -> Void
    ) {
        self.navigationTitle = navigationTitle
        self.onSelectFolder = onSelectFolder
        self.onSelectFile = onSelectFile
        self._viewModel = State(initialValue: FolderTreeViewModel(
            source: source,
            folderRepository: dependencies.folderRepository,
            fileRefRepository: dependencies.fileRefRepository,
            jsonApiClientFactory: dependencies.jsonApiClientFactory,
            sessionStateRepository: dependencies.sessionStateRepository,
            uploadService: allowsUpload ? dependencies.fileUploadService : nil
        ))
    }

    var body: some View {
        FolderTreeView(
            viewModel: self.viewModel,
            onSelectFolder: self.onSelectFolder,
            onSelectFileRef: self.onSelectFile,
            onRefresh: { await self.viewModel.load() },
            navigationTitle: self.navigationTitle
        )
    }
}
