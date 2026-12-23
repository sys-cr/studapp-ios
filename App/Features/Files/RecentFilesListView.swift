//
//  RecentFilesListView.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Chronological full list per section of the recent files
//  overview.
//
//  Shows **all** FileRefs of the chosen section (up to a hard cap),
//  sorted by date descending. Optionally a semester picker on top
//  which filters via the course range relationship.
//
//  Constraints:
//    – VoiceOver, hit targets ≥ 44 pt
//    – Works on 375 pt
//    – Strings via Localizable.xcstrings
//

import Foundation
import StudIpCore
import StudIpUI
import SwiftUI

// `RecentFilesListViewModel` lebt in `RecentFilesListViewModel.swift`.
// `personalSemesterId` + `personalGroupId` Konstanten liegen ebenfalls dort.
// `#Preview`-Szenarien liegen in `RecentFilesListView+Previews.swift`.

// MARK: - View

struct RecentFilesListView: View {
    @Bindable var viewModel: RecentFilesListViewModel
    let section: RecentFilesSection
    let onSelectFile: (FileRef) -> Void

    var body: some View {
        VStack(spacing: 0) {
            if !self.viewModel.availableSemesters.isEmpty {
                self.semesterPicker
            }
            self.content
        }
        .studAppPushedNavBar(title: self.titleKey, backTitle: "feat.files.recent.overview.title")
        .task { await self.viewModel.load() }
        .refreshable { await self.viewModel.load() }
        // No Scan-FAB on the chronological per-section list – same
        // reasoning as the overview: read-only summary, no upload
        // target. The FAB lives in `FolderTreeView`.
    }

    private var titleKey: LocalizedStringResource {
        switch self.section {
        case .opened: "feat.files.recent.section.opened.title"
        case .provided: "feat.files.recent.section.provided.title"
        case .uploadedByMe: "feat.files.recent.section.uploaded.title"
        case .personal: "feat.files.recent.section.personal.title"
        }
    }

    @ViewBuilder
    private var content: some View {
        if self.viewModel.visibleFiles.isEmpty {
            StudAppEmptyState(
                systemImage: "tray",
                title: self.emptyTitleKey,
                description: self.emptyDescriptionKey
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                // Grouping per providing course. Section `.personal`
                // renders as a single block without artificial
                // sub-headers.
                ForEach(self.viewModel.groupedVisibleFiles) { group in
                    Section {
                        ForEach(group.files) { fileRef in
                            Button {
                                self.onSelectFile(fileRef)
                            } label: {
                                RecentFileRow(fileRef: fileRef, section: self.section)
                            }
                            .buttonStyle(.plain)
                            .disabled(fileRef.isDownloadable == false)
                            .fileSaveContextMenu(fileRef)
                        }
                    } header: {
                        if self.shouldRenderGroupHeader {
                            Text(verbatim: group.title)
                                .accessibilityAddTraits(.isHeader)
                                .foregroundStyle(StudAppColor.textSecondary)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }

    /// Section headers are only rendered in sections that can at
    /// least theoretically contain multiple courses. Section
    /// `.personal` has, by definition, exactly one block – no header
    /// needed.
    private var shouldRenderGroupHeader: Bool {
        self.section != .personal
    }

    private var emptyTitleKey: LocalizedStringResource {
        switch self.section {
        case .opened: "feat.files.recent.section.opened.empty"
        case .provided: "feat.files.recent.section.provided.empty"
        case .uploadedByMe: "feat.files.recent.section.uploaded.empty"
        case .personal: "feat.files.recent.section.personal.empty"
        }
    }

    private var emptyDescriptionKey: LocalizedStringResource {
        "feat.files.recent.list.empty.description"
    }

    /// Semester picker – analogous to ``CoursesView/semesterPicker``.
    /// Plain-button menu (no SwiftUI `Picker`) because of a known
    /// reparenting bug on iOS 17.
    private var semesterPicker: some View {
        let activeId = self.viewModel.selectedSemesterId
        let activeTitle: String = {
            if let activeId,
               let opt = viewModel.availableSemesters.first(where: { $0.id == activeId }) {
                return opt.title
            }
            return String(localized: "feat.files.recent.semester.all")
        }()

        return Menu {
            Button {
                self.viewModel.selectSemester(nil)
            } label: {
                Text("feat.files.recent.semester.all")
                if activeId == nil {
                    Image(systemName: "checkmark").accessibilityHidden(true)
                }
            }
            ForEach(self.viewModel.availableSemesters) { option in
                Button {
                    self.viewModel.selectSemester(option.id)
                } label: {
                    Text(verbatim: option.title)
                    if option.id == activeId {
                        Image(systemName: "checkmark").accessibilityHidden(true)
                    }
                }
            }
        } label: {
            HStack(spacing: Spacing.xs) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .imageScale(.small)
                    .accessibilityHidden(true)
                Text(verbatim: activeTitle)
                    .font(StudAppFont.subheadline.weight(.semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .studAppSymbolFont(size: 11, weight: .semibold, relativeTo: .caption2)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.s)
            .frame(minHeight: HitTarget.minimum)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        // `accentSoft` instead of `brand.opacity(0.06)` – light/dark
        // token with proper contrast in both modes.
        .background(StudAppColor.accentSoft)
        // Inherited MainTabView brand tint cancelled – label text
        // stays `.primary` (white/black).
        .tint(Color.primary)
        .accessibilityLabel("feat.files.recent.semester.picker.a11y_label")
        .accessibilityValue(Text(verbatim: activeTitle))
        .accessibilityHint("feat.files.recent.semester.picker.a11y_hint")
    }
}
