//
//  CoursesView.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Course list.
//
//  Pure presentation view without business logic:
//    - receives a ``CoursesViewState`` (what to display)
//    - receives a `searchText` binding (search)
//    - receives two closures (`onSelect`, `onRetry`)
//
//  Constraints:
//    Full VoiceOver operability, hit-targets ≥ 44 pt
//    Works on iPhone SE / 13 mini (375 pt) without overflow
//    All user strings via `Localizable.xcstrings`
//    Status never by color alone – badge carries a number + icon context
//

import StudIpCore
import StudIpUI
import SwiftUI

/// Root view of the course list feature.
struct CoursesView: View {
    let state: CoursesViewState
    @Binding var searchText: String

    /// Sorted picker list of the known semesters. Empty = before the
    /// first sync; the picker is hidden in that case.
    let semesters: [Semester]

    /// Currently selected semester. `nil` = picker hidden
    /// (pre-sync state).
    let selectedSemesterId: String?

    let onSelect: (CourseListItem) -> Void
    /// Long press → colour of the course; `nil` hides the entry.
    var onChangeColor: ((CourseListItem) -> Void)?
    /// Loads the courses' own pictures; `nil` leaves the monograms.
    var pictures: CoursePictureSource?
    /// Lecturer names known so far; the search matches them too.
    var lecturerNames = CourseLecturerNames()
    /// Opens the forums of all courses; `nil` hides the tile above the list.
    var onOpenForums: (() -> Void)?
    /// Tells which text is searched in which courses (by ID).
    var onSearch: ((String, [String]) -> Void)?
    nonisolated let onSelectSemester: @Sendable (String) async -> Void
    let onRetry: @Sendable () async -> Void

    /// Initial visible row count before "Show more". Matches the Files
    /// tab crop pattern. Searching disables the
    /// limit (the user wants to see every match).
    private static let initialDisplayLimit: Int = 5

    /// `nil` ⇒ show all. Reset to ``initialDisplayLimit`` on creation;
    /// the user clears it by tapping the expand row.
    @State private var displayLimit: Int? = Self.initialDisplayLimit

    var body: some View {
        VStack(spacing: 0) {
            self.subBar
            self.content
        }
        .onChange(of: self.searchScope, initial: true) { _, scope in
            self.onSearch?(scope.query, scope.courseIds)
        }
    }

    /// What the search currently covers; a change asks for missing names.
    private struct SearchScope: Equatable {
        let query: String
        let courseIds: [String]
    }

    private var searchScope: SearchScope {
        guard case let .loaded(courses) = self.state else {
            return SearchScope(query: self.searchText, courseIds: [])
        }
        return SearchScope(query: self.searchText, courseIds: courses.map(\.id))
    }

    /// Sub bar – semester picker (pill) on top, always-visible inline
    /// search field below, not a `.searchable` nav-bar drawer,
    /// which is easy to overlook.
    private var subBar: some View {
        VStack(spacing: 0) {
            VStack(spacing: Spacing.s) {
                if !self.semesters.isEmpty, self.selectedSemesterId != nil {
                    self.semesterPicker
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

    private var searchField: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "magnifyingglass")
                .imageScale(.small)
                .foregroundStyle(StudAppColor.textSecondary)
                .accessibilityHidden(true)
            TextField(
                "feat.courses.search.placeholder",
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
                .accessibilityLabel(Text("feat.courses.search.clear.a11y_label"))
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

    @ViewBuilder
    private var content: some View {
        switch self.state {
        case .loading:
            StudAppLoadingIndicator(
                title: "feat.courses.loading.message",
                a11yLabel: "feat.courses.loading.a11y_label"
            )
        case let .loaded(courses):
            if courses.isEmpty {
                self.emptyView(filtered: false)
            } else {
                let filtered = Self.filter(
                    courses, by: self.searchText, lecturers: self.lecturerNames.byCourse
                )
                if filtered.isEmpty, self.lecturerNames.isLoading {
                    StudAppLoadingIndicator(title: "feat.courses.search.lecturers.loading")
                } else if filtered.isEmpty {
                    self.emptyView(filtered: true)
                } else {
                    self.listView(filtered)
                }
            }
        case let .error(message):
            StudAppErrorState(
                title: "feat.courses.error.title",
                message: LocalizedStringResource(String.LocalizationValue(message)),
                retry: .init("feat.courses.error.retry") {
                    await self.onRetry()
                }
            )
        }
    }

    private var semesterPicker: some View {
        SemesterPickerMenu(
            semesters: self.semesters,
            selectedSemesterId: self.selectedSemesterId,
            a11yLabel: "feat.courses.semester.picker.a11y_label",
            a11yHint: "feat.courses.semester.picker.a11y_hint",
            onSelect: self.onSelectSemester
        )
    }

    // MARK: - Subviews

    @ViewBuilder
    private func emptyView(filtered: Bool) -> some View {
        if filtered {
            StudAppEmptyState(
                systemImage: "magnifyingglass",
                title: "feat.courses.empty.search.title",
                description: "feat.courses.empty.search.description"
            )
        } else {
            StudAppEmptyState(
                systemImage: "graduationcap",
                title: "feat.courses.empty.title",
                description: "feat.courses.empty.description",
                primaryAction: .init("feat.courses.empty.retry") {
                    await self.onRetry()
                }
            )
        }
    }

    private func listView(_ courses: [CourseListItem]) -> some View {
        // Searching ignores the soft display limit – the user wants
        // every match, not a capped slice. Otherwise apply the crop
        // and reveal a "Show more" row.
        let isSearching = self.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        let limit = isSearching ? nil : self.displayLimit
        // Regular courses first, study groups after them in their own
        // section; the display limit applies to that combined order.
        let ordered = courses.filter { !$0.isStudyGroup } + courses.filter(\.isStudyGroup)
        let visible: [CourseListItem] = {
            guard let limit, ordered.count > limit else { return ordered }
            return Array(ordered.prefix(limit))
        }()
        let hiddenCount = ordered.count - visible.count
        let visibleCourses = visible.filter { !$0.isStudyGroup }
        let visibleStudyGroups = visible.filter(\.isStudyGroup)
        // Headers only once study groups exist – a plain course list keeps
        // its header-less look, a lone study group is still labelled.
        let showsHeaders = courses.contains(where: \.isStudyGroup)

        // Card pattern as in AnnouncementsView / Messages / Files: each
        // course row is a liquid-glass card with `.ultraThinMaterial`
        // + hairline border. List separator and default background are
        // off so the tab root's `StudAppColor.background` separates
        // cleanly from the material card in dark mode.
        return List {
            if let onOpenForums, isSearching == false {
                self.forumTile(onOpenForums)
            }
            if !visibleCourses.isEmpty {
                Section {
                    self.rows(visibleCourses)
                } header: {
                    if showsHeaders {
                        self.sectionHeader("feat.courses.section.courses")
                    }
                }
            }
            if !visibleStudyGroups.isEmpty {
                Section {
                    self.rows(visibleStudyGroups)
                } header: {
                    if showsHeaders {
                        self.sectionHeader("feat.courses.section.study_groups")
                    }
                }
            }
            if hiddenCount > 0 {
                self.loadMoreRow(hiddenCount: hiddenCount)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(
                        top: Spacing.s,
                        leading: Spacing.l,
                        bottom: Spacing.s,
                        trailing: Spacing.l
                    ))
            }
        }
        .listStyle(.plain)
        // Make the system list transparent so the tab root's shared
        // StudAppColor.background shows through.
        .scrollContentBackground(.hidden)
        .autocorrectionDisabled(true)
    }

    private func forumTile(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            StudAppTargetTile(
                title: "feat.forum.list.title",
                detail: "feat.forum.overview.tile.detail",
                symbol: .studApp(.forum)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("courses.forum")
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: Spacing.s, leading: Spacing.l, bottom: 4, trailing: Spacing.l))
    }

    private func rows(_ items: [CourseListItem]) -> some View {
        ForEach(items) { course in
            Button {
                self.onSelect(course)
            } label: {
                CourseListRow(course: course, pictures: self.pictures)
                    .background(Self.cardBackground)
            }
            .buttonStyle(.plain)
            .contextMenu {
                if let onChangeColor {
                    Button { onChangeColor(course) } label: {
                        Label("feat.courses.color.menu", systemImage: "paintpalette")
                    }
                }
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: Spacing.l, bottom: 4, trailing: Spacing.l))
        }
    }

    private func sectionHeader(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(StudAppColor.textSecondary)
            .accessibilityAddTraits(.isHeader)
    }

    /// Liquid-glass card chrome – identical to AnnouncementsView /
    /// MessagesView / AllFilesByCourseView. One shared visual
    /// recipe so all list tabs feel consistent in dark mode.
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
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 6, x: 0, y: 2)
    }

    /// Single-row "Show more" button at the end of the cropped list.
    /// Same pattern as the messages list – single tap reveals the
    /// remaining items in one step.
    private func loadMoreRow(hiddenCount: Int) -> some View {
        Button {
            self.displayLimit = nil
        } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: "ellipsis.circle")
                    .studAppSymbolFont(size: 18, weight: .semibold, relativeTo: .body)
                    .foregroundStyle(.white)
                    .accessibilityHidden(true)
                Text("feat.courses.list.load_more")
                    .font(StudAppFont.body.weight(.semibold))
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.m)
            .padding(.horizontal, Spacing.l)
            .frame(minHeight: HitTarget.minimum)
            // Light text on a solid brand background – the shared
            // load-more pattern (Messages / Announcements / Files).
            .background(StudAppColor.brand, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Local filtering

    /// Deliberately here in the view – a very thin filter without
    /// business logic. The search runs on the loaded list and the
    /// lecturers known for it.
    nonisolated static func filter(
        _ courses: [CourseListItem],
        by query: String,
        lecturers: [String: [String]] = [:]
    ) -> [CourseListItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return courses }
        let needle = trimmed.localizedLowercase
        return courses.filter { course in
            course.title.localizedLowercase.contains(needle)
                || course.number?.localizedLowercase.contains(needle) == true
                || course.lecturers.localizedLowercase.contains(needle)
                || course.semesterLabel.localizedLowercase.contains(needle)
                || lecturers[course.id, default: []].contains { $0.localizedLowercase.contains(needle) }
        }
    }
}

// MARK: - CourseListRow

/// Single course row with avatar, title, lecturer, semester, and unread badge.
///
/// Component choice:
///   - ``CourseAvatar`` – the course's picture or its monogram
///   - Title + subtitle as HStack/VStack – no `StudAppListRow` reuse,
///     because we want the avatar flush left, not the list icon.
///     All tokens come from `StudIpUI/DesignTokens`.
///
/// Avatar color: prefers the user marker (``CourseListItem/colorGroup``
/// 1–8 → `StudAppColor/courseGroupColor(_:)`); fallback is the
/// deterministic course-ID hash (`StudAppColor/color(forCourseID:)`)
/// – Stud.IP's default `gruppe == 0` therefore **still** renders
/// stable, distinct colors per course instead of showing them all in
/// the brand color.
struct CourseListRow: View {
    let course: CourseListItem
    let pictures: CoursePictureSource?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // At accessibility sizes avatar, badge and chevron go on a row of
        // their own and the texts take the full width, as many lines as
        // they need.
        StudAppAdaptiveRow(minTrailingGap: Spacing.s) {
            CourseAvatar(
                backgroundColor: self.avatarColor,
                monogram: self.course.monogram,
                url: self.course.avatarURL,
                source: self.pictures
            )
        } content: {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                self.title
                if !self.course.lecturers.isEmpty {
                    Text(verbatim: self.course.lecturers)
                        .font(StudAppFont.subheadline)
                        .foregroundStyle(StudAppColor.textSecondary)
                        .lineLimit(self.dynamicTypeSize.isAccessibilitySize ? nil : 1)
                }
                if !self.course.semesterLabel.isEmpty {
                    Text(verbatim: self.course.semesterLabel)
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
            }
        } trailing: {
            if self.course.unreadAnnouncementCount > 0 {
                self.unreadBadge
            }
            Image(systemName: "chevron.right")
                .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Spacing.m)
        .padding(.horizontal, Spacing.l)
        .frame(minHeight: HitTarget.minimum)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: self.course.title))
        .accessibilityValue(Text(verbatim: self.a11yValue))
        .accessibilityHint(Text("feat.courses.row.a11y_hint"))
        .accessibilityAddTraits(.isButton)
    }

    /// Two lines beside the avatar; at accessibility sizes all it needs,
    /// with a word too long for a line hyphenated, so the name keeps the
    /// size that ranks it above the lecturer.
    @ViewBuilder
    private var title: some View {
        if self.dynamicTypeSize.isAccessibilitySize {
            StudAppHyphenatedText(self.course.title, size: 17, weight: .medium, relativeTo: .body)
                .foregroundStyle(.primary)
        } else {
            Text(verbatim: self.course.title)
                .font(StudAppFont.body)
                .fontWeight(.medium)
                .foregroundStyle(.primary)
                .lineLimit(2)
        }
    }

    private var avatarColor: Color {
        self.course.colorGroup.map(StudAppColor.courseGroupColor)
            ?? StudAppColor.color(forCourseID: self.course.id)
    }

    /// VoiceOver value: comma-separated, only the subfields that are
    /// actually filled – avoids leading/empty commas when the
    /// lecturer line is missing.
    private var a11yValue: String {
        [self.course.lecturers, self.course.semesterLabel]
            .filter { $0.isEmpty == false }
            .joined(separator: ", ")
    }

    /// Status never by color alone – bell icon + number.
    private var unreadBadge: some View {
        HStack(spacing: Spacing.xxs) {
            Image(systemName: "bell.badge.fill")
                .imageScale(.small)
                .accessibilityHidden(true)
            Text(verbatim: "\(self.course.unreadAnnouncementCount)")
                .font(StudAppFont.footnote.weight(.semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, Spacing.xs)
        .background(StudAppColor.info.opacity(0.16), in: Capsule())
        .foregroundStyle(StudAppColor.infoOnSurface)
    }
}
