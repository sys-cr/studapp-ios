//
// BlubberNewChatSheet.swift
// App / Features / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Starting a private chat: pick people, write the first message, send.
// The chat only exists on the server once that message is out, and a
// failed attempt keeps its draft so a retry continues instead of
// leaving a second empty conversation behind, also after the form was
// closed. What the server already has is locked for the retry; everything
// else stays editable.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct BlubberNewChatSheet: View {
    let dependencies: AppDependencies
    let orgId: String
    let onCreated: (BlubberThread) -> Void
    let onClose: () -> Void

    @State private var model: BlubberNewChatModel
    @State private var confirmingDiscard = false
    @State private var confirmingClose = false

    init(
        dependencies: AppDependencies,
        orgId: String,
        onCreated: @escaping (BlubberThread) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.dependencies = dependencies
        self.orgId = orgId
        self.onCreated = onCreated
        self.onClose = onClose
        self._model = State(initialValue: BlubberNewChatModel(dependencies: dependencies, orgId: orgId))
    }

    var body: some View {
        StudAppFormSheet(
            title: "feat.blubber.new_chat.title",
            onCancel: {
                if self.model.hasUnsavedInput { self.confirmingClose = true } else { self.onClose() }
            },
            primary: .init(
                titleKey: self.model.isRetry ? "feat.blubber.new_chat.retry" : "feat.blubber.new_chat.send",
                isEnabled: self.model.canSend,
                action: {
                    Task {
                        if let thread = await self.model.send() { self.onCreated(thread) }
                    }
                }
            )
        ) {
            Form {
                if self.model.isRestoring {
                    ProgressView("feat.blubber.new_chat.restoring").frame(maxWidth: .infinity)
                }

                Section {
                    Group {
                        if self.model.selected.isEmpty == false { self.chips }
                        StudAppSearchField(
                            text: self.$model.query,
                            placeholder: "feat.blubber.new_chat.search",
                            clearA11yLabel: "feat.blubber.new_chat.search.clear"
                        )
                        if self.model.searchFailed { BlubberSearchFailedNote() }
                        ForEach(self.model.results) { person in
                            Button {
                                self.model.toggle(person)
                            } label: {
                                StudAppListRow(
                                    verbatimTitle: person.formattedName,
                                    isNavigable: false,
                                    isSelected: self.model.selected.contains(person)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .disabled(self.model.canEditRecipients == false)
                } header: {
                    Text("feat.blubber.new_chat.people")
                } footer: {
                    if self.model.hasPossiblyInvited { Text("feat.blubber.new_chat.people.fixed_hint") }
                }

                Section {
                    TextField("feat.blubber.new_chat.message", text: self.$model.message, axis: .vertical)
                        .lineLimit(3 ... 8)
                        .disabled(self.model.canEditMessage == false)
                } header: {
                    Text("feat.blubber.new_chat.message.header")
                } footer: {
                    if self.model.isMessageFixed {
                        Text("feat.blubber.new_chat.retry.fixed_hint").foregroundStyle(StudAppColor.dangerOnSurface)
                    } else if self.model.isRetry {
                        Text("feat.blubber.new_chat.retry.hint").foregroundStyle(StudAppColor.dangerOnSurface)
                    } else {
                        Text("feat.blubber.new_chat.footer")
                    }
                }

                if self.model.isRetry {
                    Button("feat.blubber.new_chat.discard", role: .destructive) {
                        if self.model.isMessageFixed {
                            self.confirmingDiscard = true
                        } else {
                            Task { await self.model.discard() }
                        }
                    }
                    .disabled(self.model.isSending)
                }
            }
        }
        .confirmationDialog(
            "feat.blubber.new_chat.discard.title",
            isPresented: self.$confirmingDiscard,
            titleVisibility: .visible,
            actions: {
                Button("feat.blubber.new_chat.discard", role: .destructive) {
                    Task { await self.model.discard() }
                }
                Button("common.cancel", role: .cancel) {}
            },
            message: { Text("feat.blubber.new_chat.discard.message") }
        )
        .confirmationDialog(
            "feat.messages.composer.discard.title",
            isPresented: self.$confirmingClose,
            titleVisibility: .visible
        ) {
            Button("feat.messages.composer.discard.confirm", role: .destructive) { self.onClose() }
            Button("feat.messages.composer.discard.keep", role: .cancel) {}
        }
        .interactiveDismissDisabled(self.model.hasUnsavedInput)
        .task { await self.model.restore() }
        .task(id: self.model.query) { await self.model.search() }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.s) {
                ForEach(self.model.selected) { person in
                    Button {
                        self.model.toggle(person)
                    } label: {
                        HStack(spacing: Spacing.xxs) {
                            Text(person.formattedName).font(StudAppFont.footnote.weight(.semibold))
                            if self.model.canRemove(person) {
                                Image(systemName: "xmark.circle.fill").imageScale(.small)
                            }
                        }
                        .padding(.horizontal, Spacing.s)
                        .padding(.vertical, Spacing.xxs)
                        .background(StudAppColor.accentSoft, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(self.model.canRemove(person) == false)
                    .accessibilityLabel(Text(person.formattedName))
                    .accessibilityHint("feat.blubber.new_chat.remove.a11y_hint")
                }
            }
            .padding(.vertical, Spacing.xxs)
        }
    }
}

/// People search, selection and the resumable send.
@Observable
@MainActor
final class BlubberNewChatModel {
    var query = ""
    var message = ""
    private(set) var results: [UserSummary] = []
    /// The last people search got no answer.
    private(set) var searchFailed = false
    private(set) var selected: [UserSummary] = []
    private(set) var isSending = false
    /// An attempt from a closed form may still be running; until it ended,
    /// nobody knows whether this form continues it.
    private(set) var isRestoring = false
    private(set) var draft: BlubberPrivateChatDraft?

    private let conversationService: BlubberConversationService
    private let userSearchRepository: any UserSearchRepository
    private let orgId: String

    convenience init(dependencies: AppDependencies, orgId: String) {
        self.init(
            conversationService: dependencies.blubberConversationService,
            userSearchRepository: dependencies.userSearchRepository,
            orgId: orgId
        )
    }

    init(
        conversationService: BlubberConversationService,
        userSearchRepository: any UserSearchRepository,
        orgId: String
    ) {
        self.conversationService = conversationService
        self.userSearchRepository = userSearchRepository
        self.orgId = orgId
    }

    /// A previous attempt stopped halfway; sending continues it.
    var isRetry: Bool {
        self.draft != nil
    }

    /// People can change until the invitations went through; the API cannot
    /// take one back.
    var canEditRecipients: Bool {
        self.isBusy == false && self.draft?.invited != true
    }

    /// Whether an invitation without an answer is behind the draft.
    var hasPossiblyInvited: Bool {
        self.canEditRecipients && self.draft?.possiblyInvitedIds != nil
    }

    /// Someone who may be in the chat already stays on the list, or they
    /// would read a message the form no longer shows them for.
    func canRemove(_ person: UserSummary) -> Bool {
        self.canEditRecipients && self.draft?.possiblyInvitedIds?.contains(person.id) != true
    }

    /// The text can change until Stud.IP may have the chat: it stores the
    /// first message with it, and an attempt whose answer was lost finds the
    /// chat again by that text.
    var canEditMessage: Bool {
        self.isBusy == false && self.isMessageFixed == false
    }

    private var isBusy: Bool {
        self.isSending || self.isRestoring
    }

    /// Whether Stud.IP may already have the first message.
    var isMessageFixed: Bool {
        self.draft?.threadId != nil || self.draft?.knownThreadIds != nil
    }

    var canSend: Bool {
        self.selected.isEmpty == false
            && self.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            && self.isBusy == false
    }

    /// Whether closing the form loses people or text: what an attempt left
    /// behind is stored, everything else is not.
    var hasUnsavedInput: Bool {
        self.isSending == false
            && (self.selected != self.draft?.participants ?? [] || self.message != self.draft?.message ?? "")
    }

    /// Shows the chat an earlier attempt left unfinished, unless a new one is
    /// already being written.
    func restore() async {
        self.isRestoring = true
        defer { self.isRestoring = false }
        guard let unfinished = await self.conversationService.unfinishedChat(orgId: self.orgId) else { return }
        guard self.draft == nil, self.isSending == false, self.selected.isEmpty, self.message.isEmpty else { return }
        self.draft = unfinished
        self.selected = unfinished.participants
        self.message = unfinished.message
    }

    /// Gives up on an unfinished chat and starts with an empty form.
    func discard() async {
        guard self.isSending == false else { return }
        self.draft = nil
        self.selected = []
        self.message = ""
        self.query = ""
        await self.conversationService.discardUnfinishedChat(orgId: self.orgId)
    }

    func toggle(_ person: UserSummary) {
        guard self.canEditRecipients else { return }
        if let index = self.selected.firstIndex(of: person) {
            guard self.canRemove(person) else { return }
            self.selected.remove(at: index)
        } else {
            self.selected.append(person)
        }
    }

    func search() async {
        let term = self.query.trimmingCharacters(in: .whitespacesAndNewlines)
        self.searchFailed = false
        guard term.count >= 3 else {
            self.results = []
            return
        }
        try? await Task.sleep(for: .milliseconds(300))
        guard Task.isCancelled == false else { return }
        let found = try? await self.userSearchRepository.search(query: term, orgId: self.orgId, limit: 20)
        guard Task.isCancelled == false else { return }
        self.searchFailed = found == nil
        self.results = found ?? []
    }

    /// Creates the chat, or keeps the draft when a step failed. A retry takes
    /// over what was edited since for the steps that are still to come.
    func send() async -> BlubberThread? {
        guard self.canSend else { return nil }
        self.isSending = true
        defer { self.isSending = false }
        let message = self.message.trimmingCharacters(in: .whitespacesAndNewlines)
        var draft = self.draft ?? BlubberPrivateChatDraft(participants: self.selected, message: message)
        if draft.invited == false { draft.participants = self.selected }
        if self.isMessageFixed == false { draft.message = message }
        let result = await self.conversationService.startPrivateChat(draft, orgId: self.orgId)
        switch result {
        case let .created(thread):
            self.draft = nil
            return thread
        case let .incomplete(pending, _):
            self.draft = pending
            return nil
        }
    }
}

/// Shown under a people search that got no answer.
struct BlubberSearchFailedNote: View {
    var body: some View {
        Text("feat.messages.composer.recipients.search_failed")
            .font(StudAppFont.footnote)
            .foregroundStyle(StudAppColor.textSecondary)
    }
}
