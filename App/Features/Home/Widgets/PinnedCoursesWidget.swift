// PinnedCoursesWidget.swift
// App / Features / Home / Widgets
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Pinned courses on the overview: one tile per course pinned in
// ``PinnedCoursesRepository``, in the course's own tone. A tap opens the
// course; a long press (and VoiceOver's actions) offers the file upload
// and, for lecturers, mass mail, announcement and the participant list.
// The host wires each action. Visible only when the slot is enabled in
// ``HomeLayoutRepository`` and at least one course is pinned.

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

struct PinnedCoursesWidget: View {
    let pinnedCourseIds: [String]
    /// Course-title lookup; `nil` while the course is not in the local cache
    /// (the tile then shows the raw ID so there is still something to tap).
    let courseTitleResolver: (String) -> String?
    /// Course ID → Stud.IP colour group.
    var colorGroups: [String: Int] = [:]
    /// Courses where the current user teaches; they get the lecturer actions.
    var lecturerCourseIds: Set<String> = []
    /// Tile tap → open the course.
    let onSelectCourse: (String) -> Void
    /// Upload action → the caller opens the course's folder tree.
    let onUploadAction: (String) -> Void
    /// Lecturer mass mail.
    var onMassMailAction: ((String) -> Void)?
    /// Lecturer announcement.
    var onAnnounceAction: ((String) -> Void)?
    /// Read-only participant list.
    var onParticipantsAction: ((String) -> Void)?

    var body: some View {
        if self.pinnedCourseIds.isEmpty {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                StudAppSectionHeading("feat.home.pinned_courses.section.title")
                    .padding(.horizontal, Spacing.xs)
                StudAppTileGrid {
                    ForEach(self.pinnedCourseIds, id: \.self) { courseId in
                        self.tile(courseId: courseId)
                    }
                }
            }
        }
    }

    private func tile(courseId: String) -> some View {
        Button {
            self.onSelectCourse(courseId)
        } label: {
            StudAppCourseTile(
                title: self.courseTitleResolver(courseId) ?? courseId,
                colorGroup: self.colorGroups[courseId]
            )
        }
        .buttonStyle(.plain)
        .contextMenu { self.actions(courseId: courseId) }
        .accessibilityActions { self.actions(courseId: courseId) }
        .accessibilityHint(Text("feat.home.pinned_courses.card.a11y_hint"))
        .accessibilityIdentifier("pinned_courses.card.open.\(courseId)")
    }

    @ViewBuilder
    private func actions(courseId: String) -> some View {
        Button {
            self.onUploadAction(courseId)
        } label: {
            Label("feat.home.pinned_courses.action.upload", systemImage: "arrow.up.doc")
        }
        if self.lecturerCourseIds.contains(courseId) {
            Button {
                self.onMassMailAction?(courseId)
            } label: {
                Label("feat.home.pinned_courses.action.massmail.label", systemImage: "envelope.badge")
            }
            Button {
                self.onAnnounceAction?(courseId)
            } label: {
                Label("feat.home.pinned_courses.action.announce.label", systemImage: "megaphone")
            }
            Button {
                self.onParticipantsAction?(courseId)
            } label: {
                Label("feat.home.pinned_courses.action.participants.label", systemImage: "person.2")
            }
        }
    }
}
