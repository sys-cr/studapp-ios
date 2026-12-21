//
//  CourseColorSheet.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Picks the colour of a course. The choice stays on this device; the
//  tones follow the colour scheme.
//

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

struct CourseColorSheet: View {
    let courseTitle: String
    let selected: Int?
    /// Saves the group; throws when it could not be stored.
    let save: (Int) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("feat.courses.color.title")
                            .font(StudAppFont.title3)
                            .accessibilityAddTraits(.isHeader)
                        Text(verbatim: self.courseTitle)
                            .font(StudAppFont.subheadline)
                            .foregroundStyle(StudAppColor.textSecondary)
                    }
                    Spacer(minLength: 0)
                    self.closeButton
                }
                StudAppColorGroupPicker(
                    selected: self.selected,
                    label: { Text("feat.courses.color.option \($0 + 1)") },
                    onSelect: self.choose
                )
                .disabled(self.saving)
                if self.failed {
                    Text("feat.courses.color.failed")
                        .font(StudAppFont.subheadline)
                        .foregroundStyle(StudAppColor.dangerOnSurface)
                }
                Text("feat.courses.color.footnote")
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
            .padding(Spacing.l)
        }
        // Full height with an opaque ground: a half-height sheet on a
        // material lets the page behind show through the text.
        .presentationDetents([.large])
        .presentationBackground(StudAppColor.background)
    }

    private var closeButton: some View {
        Button { self.dismiss() } label: {
            Image(systemName: "xmark")
                .studAppSymbolFont(size: 14, weight: .semibold, relativeTo: .subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color.secondary.opacity(0.12)))
                .frame(width: HitTarget.minimum, height: HitTarget.minimum)
                .contentShape(Circle())
        }
        .accessibilityLabel(Text("feat.courses.color.cancel"))
    }

    private func choose(_ group: Int) {
        guard group != self.selected else {
            self.dismiss()
            return
        }
        self.saving = true
        self.failed = false
        Task {
            do {
                try await self.save(group)
                self.dismiss()
            } catch {
                self.failed = true
            }
            self.saving = false
        }
    }
}

extension CourseColorService {
    /// The service on the local course store, recording each choice.
    static func local(courseRepository: any CourseRepository) -> CourseColorService {
        CourseColorService(courseRepository: courseRepository) { courseId, orgId in
            CourseColorChoices().record(courseId: courseId, orgId: orgId)
        }
    }
}
