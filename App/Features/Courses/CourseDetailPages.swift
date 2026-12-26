//
//  CourseDetailPages.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Pages behind the destination tiles of the course detail: lecturers,
//  participants and announcements. They read the detail's view model,
//  so opening one costs no second load.
//

import StudIpCore
import StudIpUI
import SwiftUI

/// Back button and page title shared by the three pages.
private struct CoursePage<Content: View>: View {
    let title: LocalizedStringResource
    @ViewBuilder let content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        StudAppContent(
            title: self.title,
            kind: .sub,
            leading: {
                StudAppBackButton(
                    title: "feat.courses.detail.description.back.title",
                    a11yLabel: "feat.courses.detail.description.back.a11y_label",
                    action: { self.dismiss() }
                )
            }
        ) {
            self.content()
        }
    }
}

/// Lecturers and tutors; students can write to each of them.
struct CourseLecturersPage: View {
    let dozenten: [UserSummary]
    let tutoren: [UserSummary]
    /// Opens a message to the lecturer; `nil` for the course's own lecturers.
    let onContact: ((UserSummary) -> Void)?

    var body: some View {
        CoursePage(title: "feat.courses.detail.widget.lecturers.title") {
            if self.dozenten.isEmpty, self.tutoren.isEmpty {
                Text("feat.courses.detail.widget.lecturers.empty")
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                self.group("feat.courses.detail.widget.lecturers.role.dozent", self.dozenten)
                self.group("feat.courses.detail.widget.lecturers.role.tutor", self.tutoren)
            }
        }
    }

    @ViewBuilder
    private func group(_ title: LocalizedStringKey, _ members: [UserSummary]) -> some View {
        if members.isEmpty == false {
            WidgetCard(title: title) {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    ForEach(members) { self.row($0) }
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ lecturer: UserSummary) -> some View {
        if let onContact {
            Button { onContact(lecturer) } label: {
                LecturerRow(lecturer: lecturer, isInteractive: true)
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("feat.courses.detail.widget.lecturers.row.a11y_hint"))
        } else {
            LecturerRow(lecturer: lecturer, isInteractive: false)
        }
    }
}

/// Participant list with messaging, for the course's lecturers.
struct CourseParticipantsPage: View {
    let dependencies: AppDependencies
    let courseId: String

    var body: some View {
        CoursePage(title: "feat.courses.participants.section.title") {
            CourseParticipantsSectionHost(
                dependencies: self.dependencies,
                courseId: self.courseId,
                initiallyExpanded: true
            )
        }
    }
}

/// All announcements of the course, newest first; lecturers can write,
/// edit and delete them.
struct CourseAnnouncementsPage: View {
    let announcements: [Announcement]
    /// Lecturers only; `nil` hides the action.
    let onCreate: (() -> Void)?
    /// Lecturers and tutors only; `nil` hides edit and delete.
    var editing: AnnouncementEditingContext?
    /// Applies a save or delete to the list.
    var onChange: (AnnouncementChange) -> Void = { _ in }

    @State private var selected: Announcement?
    @State private var actions: AnnouncementActionsModel?

    var body: some View {
        CoursePage(title: "feat.courses.detail.widget.announcements.title") {
            if let onCreate {
                Button(action: onCreate) {
                    Label("feat.courses.detail.widget.announcements.create", systemImage: "square.and.pencil")
                        .font(StudAppFont.subheadline.weight(.semibold))
                        .foregroundStyle(StudAppColor.accentOnSoft)
                        .frame(maxWidth: .infinity, minHeight: HitTarget.minimum, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Group {
                if self.announcements.isEmpty {
                    Text("feat.courses.detail.widget.announcements.empty")
                        .font(StudAppFont.subheadline)
                        .foregroundStyle(StudAppColor.textSecondary)
                } else {
                    VStack(alignment: .leading, spacing: Spacing.m) {
                        ForEach(Array(self.announcements.enumerated()), id: \.element.id) { index, announcement in
                            if index > 0 { Divider() }
                            Button { self.selected = announcement } label: {
                                HStack(alignment: .top, spacing: Spacing.s) {
                                    CourseDetailAnnouncementRow(announcement: announcement)
                                    Image(systemName: "chevron.right")
                                        .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                                        .foregroundStyle(StudAppColor.textSecondary)
                                        .accessibilityHidden(true)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint(Text("feat.courses.detail.widget.announcements.row.a11y_hint"))
                            .contextMenu {
                                if let actions = self.actions {
                                    AnnouncementActionButtons(model: actions, announcement: announcement)
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Spacing.m)
            .padding(.horizontal, Spacing.l)
            .studAppAuroraRim()
        }
        .navigationDestination(item: self.$selected) { announcement in
            AnnouncementDetailView(
                announcement: announcement,
                onAppear: { AnnouncementReadStateStore.markRead(announcement.id, orgId: announcement.orgId) },
                editing: self.editing,
                onChange: self.onChange
            )
        }
        .announcementActions(self.actions)
        .task(id: self.editing?.courseId) {
            guard let editing = self.editing, self.actions == nil else { return }
            let model = AnnouncementActionsModel(context: editing)
            model.onChange = self.onChange
            self.actions = model
        }
    }
}

/// Pages behind the destination tiles of the course detail.
enum CourseDetailPage: Hashable {
    case lecturers
    case participants
    case announcements
    /// Courseware card: the unit list or the only unit.
    case courseware(CoursewareEntry)
}

/// Announcement row: title and relative date.
private struct CourseDetailAnnouncementRow: View {
    let announcement: Announcement

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: self.announcement.topic)
                .font(StudAppFont.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
            Text(verbatim: Self.relativeFormatter.localizedString(
                for: self.announcement.mkdate, relativeTo: Date()
            ))
            .font(StudAppFont.caption)
            .foregroundStyle(StudAppColor.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// One lecturer row on the lecturer page. Avatar bubble with
/// initials + name + (optional) chevron when the row is interactive
/// (student view → tap launches the contact composer). Pure
/// presentation; the parent button decides whether to wrap it.
private struct LecturerRow: View {
    let lecturer: UserSummary
    let isInteractive: Bool

    var body: some View {
        HStack(spacing: Spacing.s) {
            self.initialsBubble
            Text(verbatim: self.lecturer.formattedName)
                .font(StudAppFont.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if self.isInteractive {
                // Brand-tinted tile around the envelope so the lila
                // glyph stays high-contrast on the card's dark-mode
                // surface (the bare `foregroundStyle(.brand)` was
                // hard to see against the `.ultraThinMaterial`
                // chrome). `.compact` size matches the row's
                // 28-pt initials bubble.
                StudAppIconTile(.systemImage("envelope"), size: .compact)
            }
        }
        .contentShape(Rectangle())
        .frame(minHeight: HitTarget.minimum, alignment: .leading)
    }

    /// 28-pt initials bubble. Avatar URLs from `meta.avatar.normal`
    /// are deliberately *not* loaded here – privacy by default
    /// (Stud.IP defaults to a generic `nobody.webp` placeholder
    /// anyway, so the visual cost is low). A future revision can
    /// opt-in once we have a cache + on-device decoder pipeline.
    private var initialsBubble: some View {
        ZStack {
            Circle()
                .fill(StudAppColor.brand.opacity(0.12))
            Text(verbatim: Self.initials(from: self.lecturer.formattedName))
                .font(StudAppFont.lato(size: 11, weight: .semibold))
                .foregroundStyle(StudAppColor.brand)
        }
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
    }

    /// Picks 1–2 uppercase initials. Strips academic titles
    /// (`Prof.`, `Dr.`, `PD`, etc.) so the bubble shows the actual
    /// person's initials and not a stack of degree prefixes.
    static func initials(from name: String) -> String {
        let stripped = name
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { token in
                let trimmed = token.trimmingCharacters(in: CharacterSet(charactersIn: "."))
                return Self.academicTitles.contains(trimmed.lowercased()) == false
                    && trimmed.isEmpty == false
            }
        let letters = stripped.prefix(2).compactMap(\.first).map { String($0).uppercased() }
        return letters.joined()
    }

    private static let academicTitles: Set<String> = [
        "prof", "dr", "phd", "pd", "dipl", "msc", "ba", "ma"
    ]
}
