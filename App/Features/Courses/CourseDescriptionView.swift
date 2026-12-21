//
//  CourseDescriptionView.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Full course description as its own push view. Description texts
//  in Stud.IP can be very long, so
//  ``CourseDetailView`` renders only the first three lines + a
//  tappable card; here we deliver the untruncated text in a
//  scrollable view with the unified nav bar.
//
//  Stud.IP's `Course.description` is plain text (HTML is currently
//  not persisted in the domain mapper – see comment in
//  ``CourseDetailView``); therefore we do not render via
//  ``SafeHtmlBodyView`` here.
//

import StudIpUI
import SwiftUI

struct CourseDescriptionView: View {
    @Environment(\.dismiss) private var dismiss

    let courseTitle: String
    let descriptionPlain: String

    var body: some View {
        StudAppContent(
            title: "feat.courses.detail.widget.description.title",
            kind: .sub,
            leading: {
                StudAppBackButton(
                    title: "feat.courses.detail.description.back.title",
                    a11yLabel: "feat.courses.detail.description.back.a11y_label",
                    action: { self.dismiss() }
                )
            }
        ) {
            self.titleBlock
            self.descriptionCard
        }
    }

    /// Title strip – course title as a 22 pt bold hero. The course
    /// number is deliberately not shown (consistent with the rest of
    /// the app: numbers belong in the course detail meta block, not
    /// in titles where they steal space from the actual name).
    private var titleBlock: some View {
        Text(verbatim: self.courseTitle)
            .font(StudAppFont.title2)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lineLimit(4)
            .accessibilityAddTraits(.isHeader)
    }

    /// Liquid-glass material card around the description body – same
    /// chrome as the body card on `AnnouncementDetailView` so push
    /// detail screens read as one family.
    private var descriptionCard: some View {
        Text(verbatim: self.descriptionPlain)
            .font(StudAppFont.body)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.l)
            .background(self.cardBackground)
            .accessibilityLabel(Text("feat.courses.detail.description.a11y_label"))
    }

    /// Shared card chrome: ultraThinMaterial fill, hairline secondary
    /// border, soft shadow. Matches MessageDetailView /
    /// AnnouncementDetailView.
    private var cardBackground: some View {
        ZStack {
            Color.clear
                .studAppMaterialBackground(
                    .ultraThin,
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.secondary.opacity(0.18), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.05), radius: 10, x: 0, y: 3)
    }
}

#Preview("Course Description") {
    NavigationStack {
        CourseDescriptionView(
            courseTitle: "Diskrete Mathematik I",
            descriptionPlain: """
            Klassische Themen der diskreten Mathematik mit Anwendungen in der Informatik. \
            Aussagenlogik, Mengen, Relationen, Funktionen, Kombinatorik, Graphentheorie, \
            algebraische Strukturen.

            Voraussetzungen: keine.
            """
        )
    }
}
