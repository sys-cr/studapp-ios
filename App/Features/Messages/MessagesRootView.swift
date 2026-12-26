//
//  MessagesRootView.swift
//  App / Features / Messages
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Feature root for the inbox.
//
//  Wires ``MessagesViewModel`` to ``MessagesView`` and owns the
//  ``NavigationStack`` for list -> detail. `navigationDestination`
//  reacts to a selected ``Message`` value and pushes
//  ``MessageDetailView``.
//
//  Mount point: tab 3 ("Messages") – see `MessagesTab` in
//  `RootView.swift`.
//

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

/// Intent driving the composer factory: the caller (compose FAB,
/// detail-view reply FAB, detail-view forward FAB) signals which
/// flavor of composer it wants. Reply and forward carry the original
/// message context they need to prefill.
enum MessageComposerIntent: Equatable {
    case new
    case reply(MessageReplyContext)
    case forward(MessageForwardContext)
}

struct MessagesRootView: View {
    @Bindable var viewModel: MessagesViewModel

    /// External binding for the selected detail push. Passed through
    /// by `MessagesTab` so the home cover widget or other external
    /// triggers can push a message directly into the detail view
    /// (cross-tab jump home -> messages detail).
    @Binding var selectedMessage: Message?

    /// the action-menu pattern multi-select bit. Bound to the action-menu's
    /// "Select" entry on `MainTabView`. Defaults to a constant
    /// `false` when callers omit it (preview paths).
    @Binding var editMode: Bool

    /// Counter that increments on each "Mark all as read"
    /// menu tap. Observed via `.onChange` and triggers the bulk path
    /// on the view-model. `0` initial value is fine because the
    /// counter is **change-driven** – comparing old vs. new fires the
    /// effect only when the value actually moves.
    var markAllReadTrigger: Int = 0

    /// Counter that increments on each "Write new message"
    /// menu tap. The compose action lives in the header action menu
    /// instead of a floating button.
    var composeTrigger: Int = 0

    /// Selected message IDs in edit mode. Owned here (not in the
    /// view-model) so the selection lives + dies with the on-screen
    /// edit session – leaving and re-entering edit mode starts
    /// empty, which matches iOS-Mail-style expectations.
    @State private var selectedMessageIds: Set<String> = []

    /// Optional – composer factory that supplies the sheet when the
    /// user triggers a composer action (new, reply, or forward).
    /// `nil` for preview inits (previews without DI stack).
    let composerFactory: (MessageComposerIntent) -> MessageComposerViewModel?

    /// Active composer sheet – `nil` means closed. Carries whichever
    /// context the factory chose for the current intent.
    @State private var composerVM: MessageComposerViewModel?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if self.viewModel.shouldShowFilter {
                    self.filterPicker
                }
                MessagesView(
                    state: self.viewModel.filteredViewState,
                    searchText: self.$viewModel.searchText,
                    onSelect: { message in
                        self.selectedMessage = message
                    },
                    onRetry: {
                        await self.viewModel.load()
                    },
                    currentUserId: self.viewModel.currentUserId,
                    editMode: self.$editMode,
                    selectedIds: self.$selectedMessageIds
                )
            }
            .studAppMainNavBar(title: "tab.messages.title")
            // Compose lives in the Messages tab's header action menu
            // ("Write new message"); primary views use the action menu
            // instead of FABs.
            .navigationDestination(item: self.$selectedMessage) { message in
                MessageDetailView(
                    message: message,
                    viewModel: self.viewModel,
                    onReply: {
                        // Open the composer unconditionally; the
                        // send path validates the message (see
                        // `MessageComposerViewModel`).
                        guard let ctx = self.replyContext(for: message) else { return }
                        self.composerVM = self.composerFactory(.reply(ctx))
                    },
                    onForward: { full in
                        self.composerVM = self.composerFactory(.forward(self.forwardContext(for: full)))
                    },
                    reportRequest: self.viewModel.reportRequest(for: message),
                    onHideSender: self.viewModel.isForeign(message)
                        ? { self.viewModel.hideSender(of: message) } : nil
                )
            }
            .refreshable {
                await self.viewModel.load(force: true)
            }
        }
        .task {
            await self.viewModel.load()
            // Smart default: when the inbox has zero unread on tab
            // entry, the Ungelesen segment is a dead-end empty
            // screen – fall back to Eingang. Latched on first
            // user-driven filter tap so we never override a manual
            // choice.
            self.viewModel.pickSmartDefaultFilterIfNeeded()
        }
        .sheet(item: self.$composerVM) { vm in
            MessageComposerView(viewModel: vm, onClose: {
                self.composerVM = nil
                Task { await self.viewModel.load() }
            })
        }
        // When the action-menu fires
        // "Mark all as read", run the bulk path on every
        // counter increment (idempotent – the view-model filters
        // already-read / own-sent entries internally).
        .onChange(of: self.markAllReadTrigger) { _, _ in
            Task { await self.viewModel.bulkMarkAsRead() }
        }
        // The header menu ends edit mode as well, so the selection is
        // dropped here rather than in the footer's buttons.
        .onChange(of: self.editMode) { _, isEditing in
            if isEditing == false { self.selectedMessageIds.removeAll() }
        }
        // A selected message that leaves the list, through the search or the
        // filter tab, is no longer selected.
        .onChange(of: self.viewModel.visibleMessages.map(\.id)) { _, visible in
            self.selectedMessageIds.formIntersection(visible)
        }
        // People are also hidden in the forum and shown again in Settings.
        .onReceive(NotificationCenter.default.publisher(for: HiddenAuthorsStore.didChangeNotification)) { _ in
            Task { await self.viewModel.reloadHiddenSenders() }
        }
        .alert(
            Text("feat.messages.bulk.failed.title"),
            isPresented: Binding(
                get: { self.viewModel.bulkFailedCount != nil },
                set: { if $0 == false { self.viewModel.bulkFailedCount = nil } }
            ),
            presenting: self.viewModel.bulkFailedCount,
            actions: { _ in Button("common.ok", role: .cancel) {} },
            message: { count in Text("feat.messages.bulk.failed.message \(count)") }
        )
        // Header-menu trigger: "Neue Nachricht verfassen". The menu
        // feeds the `composerVM` slot that opens the composer.
        .onChange(of: self.composeTrigger) { _, _ in
            self.composerVM = self.composerFactory(.new)
        }
        // Bulk-progress overlay – appears when ≥ 10 PATCHes are in
        // flight (threshold lives on the view-model). Hidden in the
        // common case of single-tap selections.
        .overlay(alignment: .bottom) {
            if let progress = self.viewModel.bulkProgress {
                MessagesBulkProgressOverlay(progress: progress)
            }
        }
        // Edit-mode footer – visible while the action-menu's
        // "Select" toggle is on. Mirrors the AnnouncementsView
        // pattern: when nothing is selected, the primary action
        // marks every visible unread message as read; when rows
        // are checked, the action narrows to the selection so the
        // user can clear individual entries one tap at a time.
        .safeAreaInset(edge: .bottom) {
            if self.editMode {
                StudAppEditModeBar(
                    leadingTitle: "feat.messages.bulk.done",
                    leadingIcon: "xmark",
                    leadingEnabled: true,
                    leadingAction: {
                        self.editMode = false
                    },
                    primaryTitle: self.selectedMessageIds.isEmpty
                        ? "feat.messages.bulk.mark_all_unread"
                        : "feat.messages.bulk.mark_selected_unread",
                    primaryEnabled: self.viewModel.canMarkAsRead(ids: self.selectedMessageIds),
                    primaryAction: {
                        let chosen = self.selectedMessageIds
                        Task { await self.viewModel.bulkMarkAsRead(ids: chosen) }
                        self.editMode = false
                    }
                )
            }
        }
    }

    /// Builds the reply context from an original message that is
    /// passed to the composer on "Reply" tap. Returns `nil` if the
    /// message has no `senderId` – the caller then skips opening the
    /// composer (the reply FAB is hidden in that state anyway, see
    /// ``MessageDetailView/canReply``).
    private func replyContext(for message: Message) -> MessageReplyContext? {
        guard let senderId = message.senderId, senderId.isEmpty == false else { return nil }
        return MessageReplyContext(
            originalSubject: message.subject,
            senderId: senderId,
            senderName: message.senderName
        )
    }

    /// Builds the forward context from an original message. Unlike
    /// reply, forward has no sender dependency – anyone can forward
    /// any message they can read, so this always returns a value.
    private func forwardContext(for message: Message) -> MessageForwardContext {
        MessageForwardContext(
            originalSubject: message.subject,
            originalBodyPlain: message.bodyPlain
        )
    }

    /// Segmented picker above the list (Inbox / Sent / Unread).
    /// Layout pattern analogous to the semester picker in the course
    /// list – a subtly colored background as a visual anchor.
    ///
    /// The "Ungelesen"-Tab carries a small brand-colored dot when
    /// there is at least one unread message. A dot instead of a
    /// numeric count – the user has
    /// already landed on the unread segment by default and gets the
    /// exact figure from the list itself; the dot only needs to
    /// answer "is there anything here at all?".
    private var filterPicker: some View {
        Picker(
            // Wraps the binding so every user-driven tap on a
            // segment latches `userPickedFilter = true` – the
            // smart-default (Eingang vs. Ungelesen) only intervenes
            // until the user expresses a preference, then we stay
            // out of the way.
            selection: Binding(
                get: { self.viewModel.selectedFilter },
                set: { newValue in
                    self.viewModel.markFilterAsUserPicked()
                    self.viewModel.selectedFilter = newValue
                }
            ),
            label: Text("feat.messages.filter.label")
        ) {
            Text("feat.messages.filter.inbox").tag(MessageFilter.inbox)
            Text("feat.messages.filter.sent").tag(MessageFilter.sent)
            HStack(spacing: 6) {
                Text("feat.messages.filter.unread")
                if self.viewModel.unreadInboxCount > 0 {
                    // 8-pt circle – small enough to read as a status
                    // dot rather than a count badge, big enough to
                    // pass the WCAG 3:1 non-text-contrast threshold
                    // against the picker chrome. Status conveyed by
                    // color **and** position next to the label, so
                    // colour-blind users still see the affordance
                    // (the dot is the only object in that hot-spot).
                    Circle()
                        .fill(StudAppColor.brand)
                        .frame(width: 8, height: 8)
                        .accessibilityLabel(Text(
                            "feat.messages.filter.unread.dot.a11y_label"
                        ))
                }
            }
            .tag(MessageFilter.unread)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s)
        // A side status bar (iPhone Duo) sits in the safe area; the tint
        // stays below the header instead of running under it.
        .background(StudAppColor.brand.opacity(0.04), ignoresSafeAreaEdges: [])
    }
}

// MARK: - Previews

#Preview("Loaded") {
    let vm = MessagesViewModel(initialState: .loaded([
        Message(
            id: "m1",
            orgId: "dev",
            subject: "Klausurplan veröffentlicht",
            bodyHtml: "<p>Der Klausurplan ist online.</p>",
            bodyPlain: "Der Klausurplan ist online.",
            senderId: "u-1",
            isRead: false,
            mkdate: Date().addingTimeInterval(-3_600),
            chdate: Date().addingTimeInterval(-3_600)
        ),
        Message(
            id: "m2",
            orgId: "dev",
            subject: "Raumänderung Vorlesung",
            bodyHtml: "<p>Vorlesung fällt aus.</p>",
            bodyPlain: "Vorlesung fällt aus.",
            senderId: "u-2",
            isRead: true,
            mkdate: Date().addingTimeInterval(-7_200),
            chdate: Date().addingTimeInterval(-7_200)
        )
    ]))
    return MessagesRootView(
        viewModel: vm,
        selectedMessage: .constant(nil),
        editMode: .constant(false),
        composerFactory: { _ in nil }
    )
}

#Preview("Loading") {
    let vm = MessagesViewModel(initialState: .loading)
    return MessagesRootView(
        viewModel: vm,
        selectedMessage: .constant(nil),
        editMode: .constant(false),
        composerFactory: { _ in nil }
    )
}

#Preview("Empty") {
    let vm = MessagesViewModel(initialState: .loaded([]))
    return MessagesRootView(
        viewModel: vm,
        selectedMessage: .constant(nil),
        editMode: .constant(false),
        composerFactory: { _ in nil }
    )
}

#Preview("Unsupported (university without MAIL_SYSTEM)") {
    let vm = MessagesViewModel(initialState: .unsupported)
    return MessagesRootView(
        viewModel: vm,
        selectedMessage: .constant(nil),
        editMode: .constant(false),
        composerFactory: { _ in nil }
    )
}

#Preview("Error") {
    let vm = MessagesViewModel(initialState: .error("feat.messages.error.network"))
    return MessagesRootView(
        viewModel: vm,
        selectedMessage: .constant(nil),
        editMode: .constant(false),
        composerFactory: { _ in nil }
    )
}

#Preview("Dynamic Type XXL") {
    let vm = MessagesViewModel(initialState: .loaded([
        Message(
            id: "m1",
            orgId: "dev",
            subject: "Klausurplan veröffentlicht",
            bodyHtml: "<p>Der Klausurplan ist online.</p>",
            bodyPlain: "Der Klausurplan ist online.",
            senderId: "u-1",
            isRead: false,
            mkdate: Date().addingTimeInterval(-3_600),
            chdate: Date().addingTimeInterval(-3_600)
        )
    ]))
    return MessagesRootView(
        viewModel: vm,
        selectedMessage: .constant(nil),
        editMode: .constant(false),
        composerFactory: { _ in nil }
    )
    .environment(\.dynamicTypeSize, .accessibility3)
}

#Preview("Dark Mode") {
    let vm = MessagesViewModel(initialState: .loaded([
        Message(
            id: "m1",
            orgId: "dev",
            subject: "Klausurplan veröffentlicht",
            bodyHtml: "<p>Online.</p>",
            bodyPlain: "Online.",
            senderId: "u-1",
            isRead: false,
            mkdate: Date(),
            chdate: Date()
        )
    ]))
    return MessagesRootView(
        viewModel: vm,
        selectedMessage: .constant(nil),
        editMode: .constant(false),
        composerFactory: { _ in nil }
    )
    .preferredColorScheme(.dark)
}
