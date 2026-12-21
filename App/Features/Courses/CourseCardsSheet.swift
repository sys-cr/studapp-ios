//
//  CourseCardsSheet.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Arranging the cards of one course page: move them, switch them off,
//  and decide whether the arrangement is this course's own or the one
//  every other course follows.
//
//  Every change lands at once as this course's own arrangement – there is
//  no "save", because there is nothing here that could be half done. The
//  two steps that reach other courses ask first, since they throw away
//  what was arranged elsewhere.
//
//  Moving works in two ways. "Sortieren" puts the list into iOS's own
//  reordering mode, where every row carries a drag handle – the switches
//  rest while it is on, because a row cannot be dragged and tapped at the
//  same time. Anyone who does not drag moves a card with the rotor's
//  "Move up" / "Move down", which stay available in both modes.
//

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

struct CourseCardsSheet: View {
    /// The course being arranged.
    let courseId: String

    /// The cards this course can fill, in the arranged order.
    let catalogue: [CourseCardSlot]

    /// Closes the sheet.
    let onDismiss: () -> Void

    @State private var layout: CourseCardLayout = .appDefault
    @State private var hasOwnLayout = false
    @State private var confirmingApplyToAll = false
    @State private var confirmingResetAll = false
    @State private var editMode: EditMode = .inactive

    private var repository: CourseLayoutRepository {
        .shared
    }

    var body: some View {
        StudAppFormSheet(
            title: "feat.courses.detail.cards.title",
            cancelTitleKey: "common.close",
            onCancel: self.onDismiss,
            primary: StudAppFormSheetPrimaryAction(
                titleKey: self.editMode.isEditing
                    ? "feat.courses.detail.cards.sort.done"
                    : "feat.courses.detail.cards.sort",
                action: { self.editMode = self.editMode.isEditing ? .inactive : .active }
            )
        ) {
            List {
                self.cardsSection
                self.scopeSection
            }
            .environment(\.editMode, self.$editMode)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear(perform: self.read)
        .confirmationDialog(
            "feat.courses.detail.cards.apply_all.title",
            isPresented: self.$confirmingApplyToAll,
            titleVisibility: .visible,
            actions: {
                Button("feat.courses.detail.cards.apply_all.confirm") {
                    self.repository.applyToAllCourses(self.layout)
                    self.read()
                }
                Button("common.cancel", role: .cancel) {}
            },
            message: { Text("feat.courses.detail.cards.apply_all.message") }
        )
        .confirmationDialog(
            "feat.courses.detail.cards.reset_all.title",
            isPresented: self.$confirmingResetAll,
            titleVisibility: .visible,
            actions: {
                Button("feat.courses.detail.cards.reset_all.confirm", role: .destructive) {
                    self.repository.resetAll()
                    self.read()
                }
                Button("common.cancel", role: .cancel) {}
            },
            message: { Text("feat.courses.detail.cards.reset_all.message") }
        )
    }

    // MARK: - Sections

    private var cardsSection: some View {
        Section {
            ForEach(self.arranged, id: \.self) { slot in
                self.row(slot)
            }
            .onMove(perform: self.move)
        } header: {
            Text("feat.courses.detail.cards.section.header")
                .foregroundStyle(StudAppColor.textSecondary)
        } footer: {
            Text(
                self.editMode.isEditing
                    ? "feat.courses.detail.cards.section.footer.sorting"
                    : "feat.courses.detail.cards.section.footer"
            )
            .foregroundStyle(StudAppColor.textSecondary)
        }
    }

    private func row(_ slot: CourseCardSlot) -> some View {
        Toggle(
            isOn: Binding(
                get: { self.layout.isVisible(slot) },
                set: { self.write(self.layout.setting(slot, visible: $0)) }
            )
        ) {
            Label(Self.title(of: slot), systemImage: Self.symbol(of: slot))
        }
        .accessibilityIdentifier("course.cards.row.\(slot.rawValue)")
        // Dragging is not the only way up: the rotor carries both moves,
        // and they stop at the ends instead of wrapping around.
        .accessibilityAction(named: Text("feat.courses.detail.cards.move_up")) {
            self.write(self.layout.moving(slot, by: -1, in: self.catalogue))
        }
        .accessibilityAction(named: Text("feat.courses.detail.cards.move_down")) {
            self.write(self.layout.moving(slot, by: 1, in: self.catalogue))
        }
    }

    private var scopeSection: some View {
        Section {
            Button {
                self.confirmingApplyToAll = true
            } label: {
                Label("feat.courses.detail.cards.apply_all", systemImage: "square.on.square")
            }
            .accessibilityIdentifier("course.cards.apply_all")

            if self.hasOwnLayout {
                Button {
                    self.repository.resetCourse(courseId: self.courseId)
                    self.read()
                } label: {
                    Label("feat.courses.detail.cards.reset_course", systemImage: "arrow.uturn.backward")
                }
                .accessibilityIdentifier("course.cards.reset_course")
            }

            Button(role: .destructive) {
                self.confirmingResetAll = true
            } label: {
                Label("feat.courses.detail.cards.reset_all", systemImage: "arrow.counterclockwise")
                    .foregroundStyle(StudAppColor.dangerOnSurface)
            }
            .accessibilityIdentifier("course.cards.reset_all")
        } footer: {
            Text(
                self.hasOwnLayout
                    ? "feat.courses.detail.cards.scope.own"
                    : "feat.courses.detail.cards.scope.default"
            )
            .foregroundStyle(StudAppColor.textSecondary)
        }
    }

    // MARK: - State

    private var arranged: [CourseCardSlot] {
        self.layout.arranged(in: self.catalogue)
    }

    private func read() {
        self.layout = self.repository.effectiveLayout(courseId: self.courseId)
        self.hasOwnLayout = self.repository.hasOwnLayout(courseId: self.courseId)
    }

    /// Every change is this course's own arrangement; the two buttons
    /// below are the only way to reach the others.
    private func write(_ layout: CourseCardLayout) {
        self.layout = layout
        self.repository.saveCourseLayout(layout, courseId: self.courseId)
        self.hasOwnLayout = true
    }

    private func move(from source: IndexSet, to destination: Int) {
        var arranged = self.arranged
        arranged.move(fromOffsets: source, toOffset: destination)
        self.write(self.layout.reordering(to: arranged))
    }

    // MARK: - Naming

    static func title(of slot: CourseCardSlot) -> LocalizedStringKey {
        switch slot {
        case .description: "feat.courses.detail.widget.description.title"
        case .schedulePlan: "feat.courses.detail.widget.schedule_plan.title"
        case .announcements: "feat.courses.detail.widget.announcements.title"
        case .lecturers: "feat.courses.detail.widget.lecturers.title"
        case .participants: "feat.courses.participants.section.title"
        case .files: "feat.courses.detail.widget.files.title"
        case .blubber: "feat.courses.detail.widget.blubber.title"
        case .tools: "feat.courses.detail.widget.tools.title"
        }
    }

    static func symbol(of slot: CourseCardSlot) -> String {
        switch slot {
        case .description: "text.alignleft"
        case .schedulePlan: "calendar"
        case .announcements: "megaphone"
        case .lecturers: "person"
        case .participants: "person.2"
        case .files: "folder"
        case .blubber: "bubble.left.and.bubble.right"
        case .tools: "wrench.and.screwdriver"
        }
    }
}
