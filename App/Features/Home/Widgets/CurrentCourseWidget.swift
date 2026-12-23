//
//  CurrentCourseWidget.swift
//  App / Features / Home / Widgets
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Current course widget.
//
//  Layout:
//    - Header: `graduationcap` icon + title "Current course" + chevron
//    - Content: course avatar (44 x 44 rounded square: the course's
//      picture, else its monogram on the course color) +
//      title (17 Lato 600) + meta (15 secondary)
//

import StudIpUI
import SwiftUI

struct CurrentCourseWidget: View {
    let course: CourseListItem
    /// Loads the course's own picture; without it the monogram stands.
    var pictures: CoursePictureSource?
    let onTap: () -> Void

    var body: some View {
        WidgetCard(
            title: "feat.home.current_course.title",
            onTap: self.onTap
        ) {
            HStack(spacing: Spacing.m) {
                CourseAvatar(
                    backgroundColor: self.course.colorGroup.map(StudAppColor.courseGroupColor)
                        ?? StudAppColor.color(forCourseID: self.course.id),
                    monogram: self.course.monogram,
                    url: self.course.avatarURL,
                    source: self.pictures,
                    size: .medium
                )

                VStack(alignment: .leading, spacing: 2) {
                    // `CourseListItem.title` is already display-cleaned
                    // (built via `Course.displayTitle` in the VM).
                    Text(verbatim: self.course.title)
                        .font(StudAppFont.body)
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(verbatim: self.course.lecturers)
                        .font(StudAppFont.subheadline)
                        .foregroundStyle(StudAppColor.textSecondary)
                        .lineLimit(1)
                }

                Spacer()
            }
        }
    }
}

#if DEBUG

    #Preview("CurrentCourseWidget") {
        CurrentCourseWidget(
            course: .previewInformatik1,
            onTap: {}
        )
        .padding()
    }

#endif
