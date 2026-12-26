//
//  StudAppHelpSheet.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Contextual help sheet – surfaces a short (<= 3 sentences) explanation
//  of a feature without leaving the current view. Hosted by each tab
//  root via the trailing action menu ("Hilfe"-entry); the sheet itself
//  is a `.sheet(isPresented:)` so callers stay declarative.
//
//  Constraints:
//   - Body kept to <= 3 sentences – anything longer belongs in
//     `docs/user/<lang>/` (long-form anwender-doku).
//   - Pure presentation – no business logic, no network, no analytics.
//   - Localized end-to-end; `HelpTopic` only carries string keys.
//   - `presentationDetents` = `.medium` + `.large` so the sheet doesn't
//     force a full-screen takeover for a 3-sentence blurb.
//

import SwiftUI

/// Self-contained help topic. Title + body live as `LocalizedStringKey`s
/// so the consumer doesn't have to do `LocalizedStringResource(...)`
/// dance. Construct from `HelpTopic.<name>` constants for the
/// pre-defined surfaces or roll your own.
/// `@unchecked Sendable`: every stored property is immutable;
/// `LocalizedStringKey` is an immutable SwiftUI value that Apple has not
/// annotated `Sendable`.
public struct HelpTopic: Hashable, Identifiable, @unchecked Sendable {
    /// Internal identifier – never shown to the user. Used for
    /// `Hashable` / `Identifiable` because `LocalizedStringKey` is
    /// neither.
    public let id: String
    /// Localized title of the topic.
    public let title: LocalizedStringKey
    /// Localized help text of the topic.
    public let body: LocalizedStringKey
    /// SF Symbol displayed alongside the title bubble. Defaults to a
    /// generic info-circle so consumers don't have to think about it.
    public let systemImage: String

    /// Creates a help topic; `systemImage` defaults to a question-mark circle.
    public init(
        id: String,
        title: LocalizedStringKey,
        body: LocalizedStringKey,
        systemImage: String = "questionmark.circle"
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.systemImage = systemImage
    }

    /// Hashes the topic by its identifier.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(self.id)
    }

    /// Topics are equal when their identifiers match.
    public static func == (lhs: HelpTopic, rhs: HelpTopic) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - Predefined topics

public extension HelpTopic {
    /// Profile + Settings card. Surfaced from the settings screen.
    static let profile = HelpTopic(
        id: "profile",
        title: "help.profile.title",
        body: "help.profile.body",
        systemImage: "person.crop.circle"
    )

    /// Semester picker + course list.
    static let coursesAndSemester = HelpTopic(
        id: "courses",
        title: "help.courses.title",
        body: "help.courses.body",
        systemImage: "graduationcap"
    )

    /// Course detail surface (detail view, schedule plan, tools card,
    /// lecturers card).
    static let courseDetail = HelpTopic(
        id: "course_detail",
        title: "help.course_detail.title",
        body: "help.course_detail.body",
        systemImage: "rectangle.stack.person.crop"
    )

    /// Announcements list.
    static let announcements = HelpTopic(
        id: "announcements",
        title: "help.announcements.title",
        body: "help.announcements.body",
        systemImage: "megaphone"
    )

    /// Events / schedule (incl. per-course schedule plan).
    static let schedule = HelpTopic(
        id: "schedule",
        title: "help.schedule.title",
        body: "help.schedule.body",
        systemImage: "calendar"
    )

    /// Home dashboard (widgets, quick access, overview cards).
    static let home = HelpTopic(
        id: "home",
        title: "help.home.title",
        body: "help.home.body",
        systemImage: "square.grid.2x2"
    )

    /// Files tab (per-course folder trees, downloads, scan).
    static let files = HelpTopic(
        id: "files",
        title: "help.files.title",
        body: "help.files.body",
        systemImage: "folder"
    )

    /// Messages tab (inbox, compose, mark-as-read).
    static let messages = HelpTopic(
        id: "messages",
        title: "help.messages.title",
        body: "help.messages.body",
        systemImage: "envelope"
    )

    /// Blubber chats (channels, unread marker, sending).
    static let blubber = HelpTopic(
        id: "blubber",
        title: "help.blubber.title",
        body: "help.blubber.body",
        systemImage: "bubble.left.and.bubble.right"
    )
}

// MARK: - Sheet view

/// Sheet body for a `HelpTopic`. Used internally by the
/// `.helpSheet(...)` modifier; exposed as a public type so previews
/// can render it without going through the modifier.
public struct StudAppHelpSheet: View {
    /// Topic to display.
    public let topic: HelpTopic
    /// Called when the user closes the sheet.
    public let onDismiss: () -> Void

    /// Creates the sheet for `topic` with a dismiss handler.
    public init(topic: HelpTopic, onDismiss: @escaping () -> Void) {
        self.topic = topic
        self.onDismiss = onDismiss
    }

    /// Icon, title and help text of the topic.
    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(spacing: Spacing.s) {
                Image(systemName: self.topic.systemImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 20, height: 20)
                    .foregroundStyle(StudAppColor.accentOnSoft)
                    .frame(width: 36, height: 36)
                    .background(
                        StudAppColor.accentSoft,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                    .accessibilityHidden(true)
                Text(self.topic.title)
                    .font(StudAppFont.title3)
                    .fontWeight(.bold)
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Spacing.s)
                Button {
                    self.onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .studAppSymbolFont(size: 14, weight: .semibold, relativeTo: .subheadline)
                        .foregroundStyle(StudAppColor.textSecondary)
                        .frame(width: 32, height: 32)
                        .background(
                            Circle().fill(Color.secondary.opacity(0.12))
                        )
                        .frame(width: HitTarget.minimum, height: HitTarget.minimum)
                        .contentShape(Circle())
                }
                .accessibilityLabel(Text("help.sheet.close.a11y_label"))
            }

            // At large text sizes the text is taller than the sheet.
            ScrollView {
                Text(self.topic.body)
                    .font(StudAppFont.body)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - View modifier

public extension View {
    /// Attaches a help sheet to the view. The sheet shows when
    /// `isPresented` flips to `true`, fits a single `HelpTopic`, and
    /// dismisses via the close button or by swiping down (drag
    /// indicator). Detents `.medium` + `.large` so the sheet doesn't
    /// take over the screen for a 3-sentence blurb.
    func helpSheet(
        topic: HelpTopic,
        isPresented: Binding<Bool>
    ) -> some View {
        self.sheet(isPresented: isPresented) {
            StudAppHelpSheet(topic: topic) {
                isPresented.wrappedValue = false
            }
            .presentationDragIndicator(.visible)
            .presentationDetents([.medium, .large])
        }
    }

    /// `item`-driven helpSheet – convenient when one view hosts
    /// multiple help topics (e.g. `MainTabView` dispatches per tab).
    /// Set `topic` to `nil` to dismiss.
    func helpSheet(topic: Binding<HelpTopic?>) -> some View {
        self.sheet(item: topic) { active in
            StudAppHelpSheet(topic: active) {
                topic.wrappedValue = nil
            }
            .presentationDragIndicator(.visible)
            .presentationDetents([.medium, .large])
        }
    }
}

// MARK: - Previews

#if DEBUG

    #Preview("Help – Course detail") {
        StudAppHelpSheet(topic: .courseDetail, onDismiss: {})
    }

    #Preview("Help – Schedule") {
        StudAppHelpSheet(topic: .schedule, onDismiss: {})
    }

    #Preview("Help – Profile dark") {
        StudAppHelpSheet(topic: .profile, onDismiss: {})
            .preferredColorScheme(.dark)
    }

#endif
