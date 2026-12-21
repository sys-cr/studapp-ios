//
//  CoursewareCourseCard.swift
//  App / Features / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Course-detail card `courseware`. It appears only when the
//  registry reports `courseware` and the course has at least one unit
//  whose root page the person may visit. The check is one request when the
//  course detail opens (the result is reused for 15 minutes); the course
//  list never asks per course. Until the answer is in, nothing is drawn –
//  no placeholder that disappears again. 403, 404, an empty list or any
//  error hide the card; the generic tools card stays as it is.
//

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

/// The card's identity in the course detail (card id for the card management).
enum CoursewareCardId {
    static let id = "courseware"
}

struct CoursewareCourseCard: View {
    let courseId: String
    let dependencies: AppDependencies
    let onOpen: (CoursewareEntry) -> Void

    @State private var model = CoursewareCardModel()

    var body: some View {
        if let entry = self.model.entry {
            Button { self.onOpen(entry) } label: {
                StudAppTargetTile(
                    title: "feat.courseware.card.title",
                    detail: self.model.detail,
                    symbol: .studApp(.courseware)
                )
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("feat.courseware.card.a11y_hint"))
            .accessibilityIdentifier("course.detail.card.\(CoursewareCardId.id)")
            .preference(key: CoursewareCardShownKey.self, value: true)
        } else {
            Color.clear.frame(height: 0)
                .accessibilityHidden(true)
                .task { await self.model.load(courseId: self.courseId, dependencies: self.dependencies) }
        }
    }
}

/// Set to `true` while the card is drawn, so the course detail can leave
/// out its web tile for the same tool.
struct CoursewareCardShownKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

/// Decides whether the card shows and where it leads.
@Observable
@MainActor
final class CoursewareCardModel {
    private(set) var entry: CoursewareEntry?
    private(set) var unitCount = 0
    private(set) var singleTitle = ""

    /// One line under the card title.
    var detail: LocalizedStringKey? {
        guard self.entry != nil else { return nil }
        if self.unitCount == 1 { return "\(self.singleTitle)" }
        return "feat.courseware.card.units \(self.unitCount)"
    }

    func load(courseId: String, dependencies: AppDependencies) async {
        guard let context = await CoursewareContext.resolve(
            courseId: courseId,
            sessions: dependencies.sessionStateRepository
        ) else { return }
        do {
            let client = try await dependencies.jsonApiClientFactory.make(forOrgId: context.orgId)
            let loaded = try await dependencies.coursewareStore.units(
                courseId: courseId, orgId: context.orgId, client: client
            )
            self.apply(units: loaded.value, context: context)
        } catch {
            self.entry = nil
        }
    }

    /// Shows the card when at least one unit opens; one unit opens directly.
    func apply(units: [CoursewareUnit], context: CoursewareContext) {
        self.entry = Self.entry(for: units, context: context)
        self.unitCount = units.count
        self.singleTitle = units.first?.title ?? ""
    }

    static func entry(for units: [CoursewareUnit], context: CoursewareContext) -> CoursewareEntry? {
        guard units.contains(where: \.rootCanVisit) else { return nil }
        if units.count == 1, let only = units.first { return .unit(context, only) }
        return .units(context)
    }
}
