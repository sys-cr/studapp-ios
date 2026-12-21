//
//  LecturerQuickActionsEditorSheet.swift
//  App / Features / Home
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Course-pin editor sheet. Lists the user's enrolled courses and
//  lets them pin any of them to the ``PinnedCoursesWidget`` on the
//  home tab. Role-neutral – students see the same UI as lecturers.
//
//  Storage: ``PinnedCoursesRepository`` (UserDefaults-backed). The
//  sheet itself is pure UI – it reads + writes through the repository
//  and re-renders the toggle list deterministically.
//
//  File name kept (`LecturerQuickActionsEditorSheet.swift`) so the
//  Xcode synchronised group does not need a manual project edit; the
//  type itself is the rename target.
//

import StudIpPlatform
import StudIpUI
import SwiftUI

struct LecturerQuickActionsEditorSheet: View {
    /// Full course list available for pinning. Caller supplies the
    /// list from the local cache (`HomeCoverViewModel.state.allCourseRows`)
    /// – the sheet itself does not run any sync; an empty list shows
    /// the empty-state copy.
    let courses: [HomePinnableCourse]
    let onDismiss: () -> Void

    @State private var pinned: [String] = PinnedCoursesRepository.shared.pinned()

    var body: some View {
        StudAppFormSheet(
            title: "feat.home.quick_actions_editor.title",
            cancelTitleKey: "feat.home.quick_actions_editor.done",
            onCancel: { self.onDismiss() }
        ) {
            Form {
                Section {
                    Text("feat.home.quick_actions_editor.cap_hint")
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
                let regularCourses = self.courses.filter { !$0.isStudyGroup }
                let studyGroups = self.courses.filter(\.isStudyGroup)
                if self.courses.isEmpty || !regularCourses.isEmpty {
                    Section {
                        if self.courses.isEmpty {
                            Text("feat.home.quick_actions_editor.empty")
                                .foregroundStyle(StudAppColor.textSecondary)
                        } else {
                            ForEach(regularCourses, id: \.id) { course in
                                self.row(courseId: course.id, courseTitle: course.title)
                            }
                        }
                    } header: {
                        Text("feat.home.quick_actions_editor.section.header")
                            .foregroundStyle(StudAppColor.textSecondary)
                    }
                }
                if !studyGroups.isEmpty {
                    Section {
                        ForEach(studyGroups, id: \.id) { course in
                            self.row(courseId: course.id, courseTitle: course.title)
                        }
                    } header: {
                        Text("feat.courses.section.study_groups")
                            .foregroundStyle(StudAppColor.textSecondary)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func row(courseId: String, courseTitle: String) -> some View {
        let isPinned = self.pinned.contains(courseId)
        return Toggle(
            isOn: Binding(
                get: { isPinned },
                set: { newValue in
                    if newValue {
                        PinnedCoursesRepository.shared.pin(courseId)
                        self.pinned = PinnedCoursesRepository.shared.pinned()
                    } else {
                        PinnedCoursesRepository.shared.unpin(courseId)
                        self.pinned = PinnedCoursesRepository.shared.pinned()
                    }
                }
            )
        ) {
            Text(verbatim: courseTitle)
        }
    }
}
