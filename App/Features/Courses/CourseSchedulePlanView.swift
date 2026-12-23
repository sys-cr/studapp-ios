//
//  CourseSchedulePlanView.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Full per-course Ablaufplan (schedule plan) – every event of the
//  course in one timeline.
//
//  Reuses ``EventListRow`` + ``EventsDaySectionHeader`` for visual
//  parity with the global Termin-Tab; the section grouping comes from
//  the same ``EventsDaySection.grouping`` helper.
//
//  Layout mirrors ``EventsView`` (future first + opt-in past toggle)
//  but constrained to the single course passed by the navigation
//  target. Tap on an event row opens ``EventDetailView``.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct CourseSchedulePlanView: View {
    @Environment(\.dismiss) private var dismiss

    @Bindable var viewModel: CourseSchedulePlanViewModel

    /// Tap on a row → the parent NavigationStack pushes
    /// ``EventDetailView``. `nil` in previews.
    var onSelectEvent: ((Event) -> Void)?

    /// Course title shown as NavigationTitle. Passed in instead of
    /// re-queried so the destination renders synchronously.
    let courseTitle: String

    /// Default false – list opens at "next upcoming on top". Toggle at
    /// the bottom appends past events.
    @State private var showPastEvents: Bool = false

    @Environment(\.studAppPrefersReducedMotion) private var reduceMotion

    var body: some View {
        Group {
            switch self.viewModel.viewState {
            case .loading:
                StudAppLoadingIndicator(
                    title: "feat.courses.schedule_plan.loading.message",
                    a11yLabel: "feat.courses.schedule_plan.loading.a11y_label"
                )
            case let .loaded(events):
                if events.isEmpty {
                    self.emptyView
                } else {
                    self.timelineList(EventsDaySection.grouping(events))
                }
            case let .error(message):
                StudAppErrorState(
                    title: "feat.courses.schedule_plan.error.title",
                    message: LocalizedStringResource(String.LocalizationValue(message)),
                    retry: .init("feat.courses.schedule_plan.error.retry") {
                        await self.viewModel.load()
                    }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(StudAppColor.background.ignoresSafeArea())
        .studAppUnifiedNavBar(
            title: "feat.courses.detail.widget.schedule_plan.title",
            kind: .sub,
            leading: {
                StudAppBackButton(
                    title: "feat.courses.schedule_plan.back.title",
                    a11yLabel: "feat.courses.schedule_plan.back.a11y_label",
                    action: { self.dismiss() }
                )
            }
        )
        .task { await self.viewModel.load() }
    }

    // MARK: - Subviews

    private var emptyView: some View {
        StudAppEmptyState(
            systemImage: "calendar",
            title: "feat.courses.schedule_plan.empty.title",
            description: "feat.courses.schedule_plan.empty.description"
        )
    }

    private func timelineList(_ allSections: [EventsDaySection]) -> some View {
        let buckets = EventsDaySection.splitByTime(allSections, now: Date())
        let hasPastEvents = buckets.past.isEmpty == false
        let displayed = self.showPastEvents
            ? buckets.future + buckets.past
            : buckets.future

        return List {
            if displayed.isEmpty, hasPastEvents {
                self.noUpcomingHint
            }
            ForEach(displayed) { section in
                Section {
                    // By position: identical events from the server would
                    // share a hash, and duplicate ids break SwiftUI's diffing.
                    ForEach(Array(section.events.enumerated()), id: \.offset) { _, event in
                        Button {
                            self.onSelectEvent?(event)
                        } label: {
                            EventListRow(event: event)
                        }
                        .buttonStyle(.plain)
                        .disabled(self.onSelectEvent == nil)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(
                            top: 2,
                            leading: Spacing.l,
                            bottom: 2,
                            trailing: Spacing.l
                        ))
                    }
                } header: {
                    EventsDaySectionHeader(section: section)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }
            if hasPastEvents {
                self.pastToggleRow
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(
                        top: Spacing.m,
                        leading: Spacing.l,
                        bottom: Spacing.m,
                        trailing: Spacing.l
                    ))
            }
        }
        .listStyle(.plain)
        // iOS 17's default section spacing must be set to 0
        // explicitly – see EventsView for the reason.
        .listSectionSpacing(0)
        .scrollContentBackground(.hidden)
    }

    private var noUpcomingHint: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "calendar.badge.checkmark")
                .imageScale(.medium)
                .foregroundStyle(StudAppColor.textSecondary)
                .accessibilityHidden(true)
            Text("feat.courses.schedule_plan.no_upcoming.title")
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(.vertical, Spacing.m)
        .padding(.horizontal, Spacing.l)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var pastToggleRow: some View {
        Button {
            withAnimation(self.reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                self.showPastEvents.toggle()
            }
        } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: self.showPastEvents ? "chevron.up.circle" : "clock.arrow.circlepath")
                    .imageScale(.medium)
                    .foregroundStyle(.white)
                    .accessibilityHidden(true)
                Text(self.showPastEvents
                    ? "feat.courses.schedule_plan.list.hide_past"
                    : "feat.courses.schedule_plan.list.show_past")
                    .font(StudAppFont.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
            }
            .padding(.vertical, Spacing.m)
            .padding(.horizontal, Spacing.l)
            .frame(minHeight: HitTarget.minimum)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(StudAppColor.brand)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Previews

#if DEBUG

    #Preview("Ablaufplan – loaded") {
        let now = Date()
        let cal = Calendar.current
        let events: [Event] = (-3 ... 6).map { offset in
            let start = cal.date(byAdding: .day, value: offset, to: now) ?? now
            let end = cal.date(byAdding: .hour, value: 2, to: start) ?? start
            return Event(
                id: "ev-\(offset)",
                orgId: "nord",
                courseId: "course-1",
                title: "Sitzung \(offset)",
                location: "HS \(offset.magnitude + 1)",
                start: start,
                end: end,
                mkdate: now,
                chdate: now
            )
        }
        let vm = CourseSchedulePlanViewModel(
            courseId: "course-1",
            initialState: .loaded(events)
        )
        return NavigationStack {
            CourseSchedulePlanView(
                viewModel: vm,
                onSelectEvent: { _ in },
                courseTitle: "Diskrete Mathematik I"
            )
        }
    }

    #Preview("Ablaufplan – empty") {
        let vm = CourseSchedulePlanViewModel(courseId: "x", initialState: .loaded([]))
        return NavigationStack {
            CourseSchedulePlanView(viewModel: vm, courseTitle: "Diskrete Mathematik I")
        }
    }

    #Preview("Ablaufplan – loading") {
        let vm = CourseSchedulePlanViewModel(courseId: "x", initialState: .loading)
        return NavigationStack {
            CourseSchedulePlanView(viewModel: vm, courseTitle: "Diskrete Mathematik I")
        }
    }

    #Preview("Ablaufplan – error") {
        let vm = CourseSchedulePlanViewModel(
            courseId: "x",
            initialState: .error("feat.courses.schedule_plan.error.network")
        )
        return NavigationStack {
            CourseSchedulePlanView(viewModel: vm, courseTitle: "Diskrete Mathematik I")
        }
    }

#endif
