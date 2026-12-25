//
//  MessagesView.swift
//  App / Features / Messages
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  List of Stud.IP messages (inbox).
//
//  Pure presentation view without business logic. Consumes a
//  ``MessagesViewState`` and exposes selection/retry callbacks.
//
//  Constraints:
//    - Full VoiceOver, hit targets >= 44 pt
//    - iPhone SE (375 pt) without overflow
//    - All user-facing strings via `Localizable.xcstrings`
//    - Status never conveyed by color alone – unread indicator as a
//      dot + label "unread", not color only
//    - Body is sanitized on delivery (see domain construction in
//      `Message.from(resource:orgId:)`); the list renders only the
//      plain-text snippet
//

import StudIpCore
import StudIpUI
import SwiftUI

/// Root presentation of the inbox list.
struct MessagesView: View {
    let state: MessagesViewState
    @Binding var searchText: String
    let onSelect: (Message) -> Void
    let onRetry: @Sendable () async -> Void

    /// Current user ID – used to distinguish sent vs. received in the
    /// row. Stud.IP's `message_user` table has `readed=0` for the
    /// sender because Stud.IP does not track a read status for the
    /// sender; without an ID comparison the row would render those
    /// messages as "unread". `nil` until a sync has run – in that
    /// case the row defensively falls back to the server-supplied
    /// `isRead` value.
    let currentUserId: String?

    /// Optional edit-mode binding mirroring the AnnouncementsView
    /// pattern. In edit mode a checkbox circle appears on each row
    /// and the row's tap toggles selection instead of opening the
    /// detail. `nil` keeps the list in plain "tap to open"-mode
    /// – used by the preview inits.
    var editMode: Binding<Bool>?

    /// Optional selection bag – the parent uses it to feed the
    /// edit-mode footer's "selection as read"-action. Only relevant
    /// when `editMode` is also passed.
    var selectedIds: Binding<Set<String>>?

    /// Initial visible row count before the user taps "Load more". Cap
    /// keeps the most-frequent action (compose) reachable above the
    /// tab bar without scrolling, and matches the visual budget
    /// of an iPhone SE screen (~5 rows fit above the FAB).
    private static let initialDisplayLimit: Int = 5

    /// `nil` ⇒ show all items. Set to ``initialDisplayLimit`` on view
    /// creation; cleared when the user taps the "Load more" row.
    @State private var displayLimit: Int? = Self.initialDisplayLimit

    var body: some View {
        VStack(spacing: 0) {
            if case .loaded = self.state {
                self.searchField
                    .padding(.horizontal, Spacing.l)
                    .padding(.vertical, Spacing.s)
            }
            self.content
        }
        .navigationTitle(Text("feat.messages.list.title"))
        .navigationBarTitleDisplayMode(.large)
    }

    /// Always-visible inline search field, as in the courses list. It sits
    /// outside the list, so it stays when the search has no match.
    private var searchField: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "magnifyingglass")
                .imageScale(.small)
                .foregroundStyle(StudAppColor.textSecondary)
                .accessibilityHidden(true)
            TextField(
                "feat.messages.search.placeholder",
                text: self.$searchText
            )
            .textFieldStyle(.plain)
            .autocorrectionDisabled(true)
            .submitLabel(.search)
            if !self.searchText.isEmpty {
                Button {
                    self.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .imageScale(.small)
                        .foregroundStyle(.tertiary)
                }
                .accessibilityLabel(Text("feat.courses.search.clear.a11y_label"))
            }
        }
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s)
        .frame(minHeight: HitTarget.minimum)
        .studAppMaterialBackground(.thin, in: Capsule())
        .overlay(
            Capsule().strokeBorder(.secondary.opacity(0.18), lineWidth: 0.5)
        )
    }

    private var content: some View {
        Group {
            switch self.state {
            case .loading:
                StudAppLoadingIndicator(
                    title: "feat.messages.loading.message",
                    a11yLabel: "feat.messages.loading.a11y_label"
                )
            case let .loaded(items):
                if items.isEmpty {
                    self.emptyView(filtered: false)
                } else {
                    let filtered = self.locallyFiltered(items, by: self.searchText)
                    if filtered.isEmpty {
                        self.emptyView(filtered: true)
                    } else {
                        self.listView(filtered)
                    }
                }
            case let .error(message):
                StudAppErrorState(
                    title: "feat.messages.error.title",
                    message: LocalizedStringResource(String.LocalizationValue(message)),
                    retry: .init("feat.messages.error.retry") {
                        await self.onRetry()
                    }
                )
            case .unsupported:
                StudAppEmptyState(
                    systemImage: "envelope.badge.shield.half.filled",
                    title: "feat.messages.unsupported.title",
                    description: "feat.messages.unsupported.description"
                )
            }
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private func emptyView(filtered: Bool) -> some View {
        if filtered {
            StudAppEmptyState(
                systemImage: "magnifyingglass",
                title: "feat.messages.empty.search.title",
                description: "feat.messages.empty.search.description"
            )
        } else {
            StudAppEmptyState(
                systemImage: "tray",
                title: "feat.messages.empty.title",
                description: "feat.messages.empty.description",
                primaryAction: .init("feat.messages.empty.retry") {
                    await self.onRetry()
                }
            )
        }
    }

    private func listView(_ items: [Message]) -> some View {
        // When the user searches, ignore the soft display limit – they
        // expect to see every match, not the first 5. Otherwise crop to
        // `displayLimit` and reveal a "Load more" row at the end. The
        // crop keeps the compose FAB reachable on first open (the
        // dominant action when entering this tab) and avoids paying for
        // hundreds of rows we never scroll to.
        let isSearching = self.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        let limit = isSearching ? nil : self.displayLimit
        let visible: [Message] = {
            guard let limit, items.count > limit else { return items }
            return Array(items.prefix(limit))
        }()
        let hiddenCount = items.count - visible.count

        // Card pattern as in AnnouncementsView/Files: each row renders as
        // a liquid-glass card with `.ultraThinMaterial` + hairline border;
        // list separator and default background are off, so the material
        // card separates clearly from the anthracite dark-mode background.
        let isEditing = self.editMode?.wrappedValue ?? false
        return List {
            ForEach(visible) { item in
                let isSelected = self.selectedIds?.wrappedValue.contains(item.id) ?? false
                Button {
                    if isEditing {
                        self.toggleSelection(item.id)
                    } else {
                        self.onSelect(item)
                    }
                } label: {
                    HStack(spacing: Spacing.s) {
                        if isEditing {
                            // Mirrors AnnouncementsView: brand-tinted
                            // checkmark in edit mode, secondary outline
                            // otherwise. VoiceOver picks up the
                            // selection state via `.isSelected`-trait
                            // below.
                            Image(systemName: isSelected
                                ? "checkmark.circle.fill"
                                : "circle")
                                .font(StudAppFont.lato(size: 22, weight: .regular))
                                .foregroundStyle(isSelected
                                    ? StudAppColor.brand
                                    : StudAppColor.textSecondary)
                                .accessibilityHidden(true)
                        }
                        MessageListRow(message: item, currentUserId: self.currentUserId)
                            .background(Self.cardBackground)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isEditing
                    ? (isSelected ? [.isSelected, .isButton] : .isButton)
                    : .isButton)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: Spacing.l, bottom: 4, trailing: Spacing.l))
            }
            if hiddenCount > 0 {
                self.loadMoreRow
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(
                        top: Spacing.s,
                        leading: Spacing.l,
                        bottom: Spacing.s,
                        trailing: Spacing.l
                    ))
            }
        }
        .listStyle(.plain)
        // Make the system list transparent so the tab root's shared
        // StudAppColor.background shows through.
        .scrollContentBackground(.hidden)
    }

    /// Liquid-glass card chrome – identical to AnnouncementsView /
    /// AllFilesByCourseView so all lists feel the same in dark mode.
    private static var cardBackground: some View {
        ZStack {
            Color.clear
                .studAppMaterialBackground(
                    .ultraThin,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.secondary.opacity(0.18), lineWidth: 0.5)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 6, x: 0, y: 2)
    }

    /// Single-row "Load more" button rendered as the last list cell.
    /// Tapping clears the soft display limit and reveals the remaining
    /// items in one step.
    private var loadMoreRow: some View {
        Button {
            self.displayLimit = nil
        } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: "ellipsis.circle")
                    .studAppSymbolFont(size: 18, weight: .semibold, relativeTo: .body)
                    .foregroundStyle(.white)
                    .accessibilityHidden(true)
                Text("feat.messages.list.load_more")
                    .font(StudAppFont.body.weight(.semibold))
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.m)
            .padding(.horizontal, Spacing.l)
            .frame(minHeight: HitTarget.minimum)
            // Light text on a solid brand background. The brand color
            // adapts to light/dark (light: #5D3DC0, dark: #7D5EE8); white
            // text keeps contrast on both.
            .background(StudAppColor.brand, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("feat.messages.list.load_more.a11y_hint"))
    }

    // MARK: - Local filtering

    private func locallyFiltered(
        _ items: [Message],
        by query: String
    ) -> [Message] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return items }
        let needle = trimmed.localizedLowercase
        return items.filter { item in
            item.subject.localizedLowercase.contains(needle)
                || (item.senderName?.localizedLowercase.contains(needle) ?? false)
                || item.bodyPlain.localizedLowercase.contains(needle)
        }
    }

    private func toggleSelection(_ id: String) {
        guard let selectedIds else { return }
        if selectedIds.wrappedValue.contains(id) {
            selectedIds.wrappedValue.remove(id)
        } else {
            selectedIds.wrappedValue.insert(id)
        }
    }
}

// MARK: - MessageListRow

/// Single inbox row with subject, sender, snippet, date, and an unread
/// indicator.
///
/// The unread indicator combines a colored dot (brand accent) with
/// an accessibility value "unread" so the status stays detectable in
/// high-contrast mode as well.
struct MessageListRow: View {
    let message: Message

    /// Current user ID – when `message.senderId == currentUserId`,
    /// the message was sent by the user and is **always rendered as
    /// read** (no bold subject, no indicator dot). Stud.IP's
    /// `message_user.readed` for the sender is always `0` and not
    /// semantically "unread", but "no read status defined".
    let currentUserId: String?

    /// `true` if the logged-in user sent the message themselves.
    /// Sent messages have no unread semantics for the sender – they
    /// are visually treated as read, regardless of the server flag.
    private var isSentByMe: Bool {
        guard let me = currentUserId, let sender = message.senderId else { return false }
        return sender == me
    }

    /// Sender name for the row; left out for the user's own messages.
    private var senderName: String? {
        guard self.isSentByMe == false, let name = self.message.senderName, name.isEmpty == false else {
            return nil
        }
        return name
    }

    /// Effective read status for the display: sent is always
    /// "read".
    private var displayedAsRead: Bool {
        self.isSentByMe || self.message.isRead
    }

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            self.unreadIndicator

            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(verbatim: self.message.subject)
                    .font(StudAppFont.body)
                    .fontWeight(self.displayedAsRead ? .regular : .semibold)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                if let senderName {
                    Text(verbatim: senderName)
                        .font(StudAppFont.subheadline)
                        .foregroundStyle(StudAppColor.textSecondary)
                        .lineLimit(1)
                }

                if !self.message.bodyPlain.isEmpty {
                    Text(verbatim: self.message.bodyPlain)
                        .font(StudAppFont.subheadline)
                        .foregroundStyle(StudAppColor.textSecondary)
                        .lineLimit(2)
                }

                StudAppRelativeTimestamp(
                    date: self.message.mkdate,
                    action: self.isSentByMe ? .sent : .received
                )
                .font(StudAppFont.footnote)
                .foregroundStyle(StudAppColor.textSecondary)
            }

            Spacer(minLength: Spacing.s)

            Image(systemName: "chevron.right")
                .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Spacing.m)
        .padding(.horizontal, Spacing.l)
        .frame(minHeight: HitTarget.minimum)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: self.accessibilityTitle))
        .accessibilityValue(self.accessibilityValue)
        .accessibilityHint(Text("feat.messages.row.a11y_hint"))
        .accessibilityAddTraits(.isButton)
    }

    /// Dot on the left – colored for unread messages, transparent for
    /// read (or sent-by-me) ones (acts as a spacer). No "color-only"
    /// status: the bold subject (`fontWeight: .semibold`) carries the
    /// second line of defense.
    private var unreadIndicator: some View {
        Circle()
            .fill(self.displayedAsRead ? Color.clear : StudAppColor.brand)
            .frame(width: 10, height: 10)
            .padding(.top, 8)
            .accessibilityHidden(true)
    }

    /// VoiceOver label: the subject, then the sender when there is one.
    private var accessibilityTitle: String {
        [self.message.subject, self.senderName].compactMap { $0 }.joined(separator: ", ")
    }

    /// VoiceOver value: combines the read state ("unread" / "read")
    /// with the plain body. Unread is prefixed so the user hears it
    /// before the body and doesn't have to guess.
    private var accessibilityValue: Text {
        let status: LocalizedStringKey = self.displayedAsRead
            ? "feat.messages.row.read.a11y"
            : "feat.messages.row.unread.a11y"
        return Text(status) + Text(verbatim: " ") + Text(verbatim: self.message.bodyPlain)
    }
}
