//
//  RecentFilesScene.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Sheet container for the recent files overview.
//
//  Self-contained navigation: overview (3 sections x max. 3 items) →
//  chronological full list per section → file tap (download +
//  ``QuickLookPreview``).
//
//  Typically invoked from the home cover as a sheet via the
//  ``RecentFilesWidget`` (routing via ``HomeTabTarget``).
//

import StudIpCore
import StudIpUI
import SwiftUI

/// Push destinations inside the recent files sheet navigation.
enum RecentFilesNavTarget: Hashable {
    case fullList(RecentFilesSection)
}

/// Sheet root for the recent files overview. Hosts its own
/// `NavigationStack` instance, its own QuickLook preview slot and
/// its own download banner. May exist in parallel to the tab view.
struct RecentFilesScene: View {
    let dependencies: AppDependencies

    /// Invoked when the user wants to close the sheet. The caller
    /// closes the sheet (e.g. `showingRecentFilesSheet = false`).
    let onDismiss: () -> Void

    @State private var path: [RecentFilesNavTarget] = []
    @State private var overviewVM: RecentFilesOverviewViewModel?
    @State private var listVMCache: [RecentFilesSection: RecentFilesListViewModel] = [:]

    /// Resolves a tapped file into the preview sheet; the sheet runs the
    /// download itself.
    @State private var filePreview: FilePreviewResolver

    init(dependencies: AppDependencies, onDismiss: @escaping () -> Void) {
        self.dependencies = dependencies
        self.onDismiss = onDismiss
        self._filePreview = State(initialValue: FilePreviewResolver(
            sessionStateRepository: dependencies.sessionStateRepository
        ))
    }

    var body: some View {
        NavigationStack(path: self.$path) {
            Group {
                if let overviewVM {
                    RecentFilesOverviewView(
                        viewModel: overviewVM,
                        onSelectFile: self.filePreview.open(_:),
                        onSelectSection: { section in
                            self.ensureListVM(for: section)
                            self.path.append(.fullList(section))
                        },
                        // The overview hosts the leading "Overview"
                        // close affordance inside its unified nav bar
                        // (same pattern as `AnnouncementsRootView`).
                        onClose: { self.onDismiss() }
                    )
                } else {
                    StudAppLoadingIndicator(
                        title: "feat.files.loading.message",
                        a11yLabel: "feat.files.loading.a11y_label"
                    )
                }
            }
            .navigationDestination(for: RecentFilesNavTarget.self) { target in
                switch target {
                case let .fullList(section):
                    if let viewModel = self.listVMCache[section] {
                        RecentFilesListView(
                            viewModel: viewModel,
                            section: section,
                            onSelectFile: self.filePreview.open(_:)
                        )
                    }
                }
            }
        }
        .task {
            self.ensureOverviewVM()
            await self.overviewVM?.load()
        }
        // Reload on sheet dismiss so the "recently opened" section
        // refreshes its ordering.
        .filePreviewPresentation(
            self.filePreview,
            downloadService: self.dependencies.fileDownloadService,
            onSheetDismiss: { Task { await self.overviewVM?.load() } }
        )
    }

    // MARK: - VM lifecycle

    private func ensureOverviewVM() {
        if self.overviewVM == nil {
            self.overviewVM = RecentFilesOverviewViewModel(
                fileRefRepository: self.dependencies.fileRefRepository,
                folderRepository: self.dependencies.folderRepository,
                courseRepository: self.dependencies.courseRepository,
                userProfileRepository: self.dependencies.userProfileRepository,
                sessionStateRepository: self.dependencies.sessionStateRepository
            )
        }
    }

    /// Creates the list's model when its row is tapped, not while the
    /// destination is being built.
    private func ensureListVM(for section: RecentFilesSection) {
        guard self.listVMCache[section] == nil else { return }
        self.listVMCache[section] = RecentFilesListViewModel(
            section: section,
            fileRefRepository: self.dependencies.fileRefRepository,
            folderRepository: self.dependencies.folderRepository,
            courseRepository: self.dependencies.courseRepository,
            semesterRepository: self.dependencies.semesterRepository,
            userProfileRepository: self.dependencies.userProfileRepository,
            sessionStateRepository: self.dependencies.sessionStateRepository
        )
    }
}
