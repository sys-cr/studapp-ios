//
//  AllFilesByCourseView.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Root view of the files tab:
//  semester picker + search field share a sub-bar strip
//  below the main nav bar, files appear as liquid-glass cards
//  grouped by course with a brand-coloured left stripe, and each
//  course block crops to the first few files plus an "X more in
//  course" expand row.
//
//  Tap on the block header → drill into the respective course
//  (FilesNavTarget.courseRoot). Tap on a file row → caller
//  (``FilesRootView``) starts the download.
//
//  Constraints:
//    – Hit targets ≥ 44 pt, VoiceOver labels.
//    – Works on 375 pt.
//    – Strings via `Localizable.xcstrings`.
//    – Status never by colour alone – the brand stripe is decorative,
//      meaning is carried by the course title above and the file
//      icons themselves.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct AllFilesByCourseView: View {
    @Bindable var viewModel: AllFilesByCourseViewModel

    /// Tap on a file row → caller starts the download via
    /// `FileDownloadService` and opens the QuickLook sheet.
    let onSelectFile: (FileRef) -> Void

    /// Tap on a course block header → caller pushes the
    /// `.courseRoot` entry onto the NavigationStack so the user can
    /// drill into the folder tree of the course.
    let onSelectCourse: (_ courseId: String, _ courseTitle: String) -> Void

    /// Tap on the "my files" card at the top → caller pushes
    /// `.userRoot(...)` for the personal area.
    let onSelectPersonal: (_ userId: String, _ displayName: String) -> Void

    @State private var searchText: String = ""

    /// IDs of course blocks the user has manually expanded with the
    /// "X more in course" row. Resets only when the view goes away.
    @State private var expandedGroupIds: Set<String> = []

    /// Number of files shown per group before the expand row appears.
    private static let initialFilesPerGroup: Int = 4

    var body: some View {
        VStack(spacing: 0) {
            self.subBar
            self.content
        }
        .background(StudAppColor.background.ignoresSafeArea())
        .task { await self.viewModel.load() }
        .refreshable { await self.viewModel.load() }
        // No Scan-FAB on this overview – uploads only happen inside
        // a course's folder hierarchy (`FolderTreeView`) or the
        // personal-files view, so the affordance belongs there. A
        // FAB on this list-of-lists would invite scans without a
        // target folder.
    }

    // MARK: - Sub bar (semester picker + search)

    /// The strip below the main nav bar – matches the SubBar pattern
    /// of `StudAppContent` (horizontal Spacing.l padding, divider at
    /// the bottom). Two rows: the semester picker pill, then the
    /// search field. Both hidden when no semesters are known yet
    /// (before the first sync); the search field stays visible since
    /// it has no precondition.
    private var subBar: some View {
        VStack(spacing: 0) {
            VStack(spacing: Spacing.s) {
                if !self.viewModel.availableSemesters.isEmpty,
                   self.viewModel.selectedSemesterId != nil {
                    self.semesterPickerPill
                }
                self.searchField
            }
            .padding(.horizontal, Spacing.l)
            .padding(.top, Spacing.m)
            .padding(.bottom, Spacing.s + 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
        }
    }

    /// Liquid-glass pill – same chrome as the semester picker in the
    /// courses view (`thinMaterial` capsule, hairline brand border,
    /// brand-tinted text). A `Menu` with plain `Button`s; chosen
    /// against `Picker` for the same reason as ``CoursesView`` (the
    /// SwiftUI 17 `Picker`-in-`Menu` warning when an async write
    /// happens during the menu lifecycle).
    private var semesterPickerPill: some View {
        let sorted = self.viewModel.availableSemesters.sorted(by: Semester.chronological)
        let activeId = self.viewModel.selectedSemesterId ?? ""
        let activeTitle = sorted.first(where: { $0.id == activeId })?.title
            ?? sorted.first?.title
            ?? ""

        return Menu {
            ForEach(sorted, id: \.id) { semester in
                Button {
                    self.viewModel.selectSemester(semester.id)
                } label: {
                    Text(verbatim: self.menuOptionLabel(for: semester))
                    if semester.id == activeId {
                        Image(systemName: "checkmark").accessibilityHidden(true)
                    }
                }
            }
        } label: {
            HStack(spacing: Spacing.xs) {
                // Stud.IP's own schedule icon instead of an SF Symbol –
                // consistent brand iconography across course / semester affordances.
                StudAppIcon(.schedule)
                    .frame(width: 14, height: 14)
                    .accessibilityHidden(true)
                Text(verbatim: activeTitle)
                    .font(StudAppFont.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: Spacing.xs)
                Image(systemName: "chevron.up.chevron.down")
                    .studAppSymbolFont(size: 11, weight: .semibold, relativeTo: .caption2)
                    .accessibilityHidden(true)
            }
            // `.primary` text as in CoursesView – brand purple on dark
            // `accentSoft` gives only ~3.8:1, well below WCAG AA.
            // Surface + border carry the branding, text stays readable
            // (white in dark mode, black in light mode).
            .foregroundStyle(.primary)
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.s)
            .frame(minHeight: HitTarget.minimum)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(StudAppColor.accentSoft, in: Capsule())
            .overlay(
                Capsule().strokeBorder(
                    StudAppColor.brand.opacity(0.40),
                    lineWidth: 0.5
                )
            )
        }
        .menuStyle(.borderlessButton)
        // Inherited brand-tint of MainTabView overrides
        // foregroundStyle on the label – explicit tint(.primary)
        // breaks that inheritance so the label renders in white
        // (dark mode) / black (light mode), with brand identity
        // carried by the surface + border instead.
        .tint(Color.primary)
        .accessibilityLabel("feat.courses.semester.picker.a11y_label")
        .accessibilityValue(Text(verbatim: activeTitle))
        .accessibilityHint("feat.courses.semester.picker.a11y_hint")
    }

    private func menuOptionLabel(for semester: Semester) -> String {
        guard semester.isCurrent else { return semester.title }
        let marker = String(localized: "feat.courses.semester.current_marker")
        return "\(semester.title) \(marker)"
    }

    private var searchField: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "magnifyingglass")
                .imageScale(.small)
                .foregroundStyle(StudAppColor.textSecondary)
                .accessibilityHidden(true)
            TextField(
                "feat.files.all_by_course.search.placeholder",
                text: self.$searchText
            )
            .textFieldStyle(.plain)
            .autocorrectionDisabled(true)
            .submitLabel(.search)
            if !self.searchText.isEmpty {
                Button {
                    self.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .imageScale(.small)
                        .foregroundStyle(.tertiary)
                }
                .accessibilityLabel(Text("feat.files.all_by_course.search.clear.a11y_label"))
            }
        }
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s)
        .frame(minHeight: HitTarget.minimum)
        .studAppMaterialBackground(.thin, in: Capsule())
        .overlay(
            Capsule().strokeBorder(.secondary.opacity(0.18), lineWidth: 0.5)
        )
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if self.viewModel.isLoading, self.viewModel.loadedFiles.isEmpty {
            StudAppLoadingIndicator(
                title: "feat.files.loading.message",
                a11yLabel: "feat.files.loading.a11y_label"
            )
        } else {
            let groups = self.viewModel.visibleGroups(searchText: self.searchText)
            if groups.isEmpty, self.viewModel.currentUserId == nil {
                StudAppEmptyState(
                    systemImage: "tray",
                    title: "feat.files.all_by_course.empty.title",
                    description: "feat.files.all_by_course.empty.description"
                )
            } else {
                self.scrollBody(groups: groups)
            }
        }
    }

    private func scrollBody(groups: [AllFilesByCourseViewModel.Group]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                if let userId = self.viewModel.currentUserId {
                    self.personalFilesCard(userId: userId)
                }
                ForEach(groups) { group in
                    self.groupSection(for: group)
                }
                if groups.isEmpty {
                    // Personal card shown but no course files (yet).
                    StudAppEmptyState(
                        systemImage: "tray",
                        title: "feat.files.all_by_course.empty.title",
                        description: "feat.files.all_by_course.empty.description"
                    )
                }
            }
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.l)
        }
        .scrollContentBackground(.hidden)
    }

    // MARK: - Personal files card

    private func personalFilesCard(userId: String) -> some View {
        let displayName = self.viewModel.currentUserDisplayName
            ?? String(localized: "feat.files.personal.default_title")
        return Button {
            self.onSelectPersonal(userId, displayName)
        } label: {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(StudAppColor.brand)
                    .frame(width: 8)
                HStack(spacing: Spacing.m) {
                    // Brand-tinted tile – matches the folder rows
                    // in `FolderTreeView` so personal-files cards
                    // and folder-tree rows read with the same
                    // visual rhythm. Avoids the bare purple glyph on
                    // dark-mode surfaces.
                    StudAppIconTile(.systemImage("person.crop.circle.fill"))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("feat.files.personal.row_title")
                            .font(StudAppFont.body)
                            .fontWeight(.medium)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text("feat.files.personal.row_subtitle")
                            .font(StudAppFont.footnote)
                            .foregroundStyle(StudAppColor.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, Spacing.m)
                .padding(.vertical, Spacing.m)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: HitTarget.minimum)
            .background(Self.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("feat.files.personal.row_title"))
        .accessibilityHint(Text("feat.files.personal.row.a11y_hint"))
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - Course group section

    /// One block per course (or the personal area). Header is the
    /// course title (NO course number – that's reserved for the
    /// detail view; in lists it just steals space from the title and
    /// the user reads `<INF26.042>` as noise). Below: up to N file
    /// cards, optionally followed by an "X more in course" expand row.
    private func groupSection(for group: AllFilesByCourseViewModel.Group) -> some View {
        let isExpanded = self.expandedGroupIds.contains(group.id)
        let visibleFiles: [FileRef] = isExpanded
            ? group.files
            : Array(group.files.prefix(Self.initialFilesPerGroup))
        let hiddenCount = group.files.count - visibleFiles.count
        let stripeColor: Color = group.courseRef.map {
            StudAppColor.color(forCourseID: $0.id)
        } ?? StudAppColor.brand

        return VStack(alignment: .leading, spacing: Spacing.s) {
            self.groupHeader(for: group)
            VStack(spacing: Spacing.s) {
                ForEach(visibleFiles) { fileRef in
                    self.fileCard(fileRef, stripeColor: stripeColor)
                }
                if hiddenCount > 0 {
                    self.expandRow(for: group, hiddenCount: hiddenCount)
                }
            }
        }
    }

    /// Block header – course title only, tappable when `courseRef` is
    /// set (drills into the course root via the caller).
    @ViewBuilder
    private func groupHeader(for group: AllFilesByCourseViewModel.Group) -> some View {
        if let courseRef = group.courseRef {
            Button {
                self.onSelectCourse(courseRef.id, courseRef.title)
            } label: {
                HStack(spacing: Spacing.xs) {
                    Text(verbatim: group.title)
                        .font(StudAppFont.subheadline.weight(.semibold))
                        .foregroundStyle(StudAppColor.textSecondary)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .studAppSymbolFont(size: 11, weight: .semibold, relativeTo: .caption2)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: HitTarget.minimum)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text("feat.files.all_by_course.course_header.a11y_hint"))
            .accessibilityAddTraits([.isHeader, .isButton])
        } else {
            Text(verbatim: group.title)
                .font(StudAppFont.subheadline.weight(.semibold))
                .foregroundStyle(StudAppColor.textSecondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// File card – liquid-glass material with a 4-pt brand-coloured
    /// left stripe matching the course. The stripe is purely visual
    /// (a quick scan anchor when scanning blocks); the row content
    /// (`RecentFileRow`) carries the full meaning incl. the lock
    /// state for non-downloadable files.
    private func fileCard(_ fileRef: FileRef, stripeColor: Color) -> some View {
        Button {
            self.onSelectFile(fileRef)
        } label: {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(stripeColor)
                    .frame(width: 8)
                RecentFileRow(
                    fileRef: fileRef,
                    section: .provided
                )
                .padding(.horizontal, Spacing.m)
                .padding(.vertical, Spacing.s + 2)
            }
            .frame(minHeight: HitTarget.minimum)
            .background(Self.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(fileRef.isDownloadable == false)
        .fileSaveContextMenu(fileRef)
    }

    /// Expand row at the bottom of a group – same chrome as a file
    /// card but with an "ellipsis.circle" icon and the localized
    /// "N more in course" label. Tap promotes the group to the
    /// expanded set; we never collapse again (one-way affordance,
    /// matches the messages list "Load more" pattern).
    private func expandRow(
        for group: AllFilesByCourseViewModel.Group,
        hiddenCount: Int
    ) -> some View {
        Button {
            self.expandedGroupIds.insert(group.id)
        } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: "ellipsis.circle")
                    .studAppSymbolFont(size: 16, weight: .semibold, relativeTo: .callout)
                    .foregroundStyle(.white)
                    .accessibilityHidden(true)
                Text("feat.files.all_by_course.expand_more")
                    .font(StudAppFont.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.s + 2)
            .frame(minHeight: HitTarget.minimum)
            // Light text on a solid brand background – consistent with
            // the Messages / Courses / Announcements load-more pattern.
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(StudAppColor.brand)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Shared card chrome – `.ultraThinMaterial` fill + hairline
    /// secondary border + a low shadow for that soft floating feel.
    private static var cardBackground: some View {
        ZStack {
            Color.clear
                .studAppMaterialBackground(
                    .ultraThin,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.secondary.opacity(0.18), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.04), radius: 6, x: 0, y: 2)
    }
}

// MARK: - Previews

#Preview("Empty") {
    let vm = AllFilesByCourseViewModel(
        loadedFiles: [],
        availableSemesters: [],
        selectedSemesterId: nil
    )
    return NavigationStack {
        AllFilesByCourseView(
            viewModel: vm,
            onSelectFile: { _ in },
            onSelectCourse: { _, _ in },
            onSelectPersonal: { _, _ in }
        )
    }
}
