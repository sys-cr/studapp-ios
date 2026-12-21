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
// leaving a second empty conversation behind.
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
            onCancel: self.onClose,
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
                Section {
                    if self.model.selected.isEmpty == false { self.chips }
                    StudAppSearchField(
                        text: self.$model.query,
                        placeholder: "feat.blubber.new_chat.search",
                        clearA11yLabel: "feat.blubber.new_chat.search.clear"
                    )
                    ForEach(self.model.results) { person in
                        Button {
                            self.model.toggle(person)
                        } label: {
                            StudAppListRow(
                                title: LocalizedStringKey(person.formattedName),
                                isNavigable: false,
                                isSelected: self.model.selected.contains(person)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("feat.blubber.new_chat.people")
                }

                Section {
                    TextField("feat.blubber.new_chat.message", text: self.$model.message, axis: .vertical)
                        .lineLimit(3 ... 8)
                } header: {
                    Text("feat.blubber.new_chat.message.header")
                } footer: {
                    if self.model.isRetry {
                        Text("feat.blubber.new_chat.retry.hint").foregroundStyle(StudAppColor.dangerOnSurface)
                    } else {
                        Text("feat.blubber.new_chat.footer")
                    }
                }
            }
        }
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
                            Image(systemName: "xmark.circle.fill").imageScale(.small)
                        }
                        .padding(.horizontal, Spacing.s)
                        .padding(.vertical, Spacing.xxs)
                        .background(StudAppColor.accentSoft, in: Capsule())
                    }
                    .buttonStyle(.plain)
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
    private(set) var selected: [UserSummary] = []
    private(set) var isSending = false
    private(set) var draft: BlubberPrivateChatDraft?

    private let dependencies: AppDependencies
    private let orgId: String

    init(dependencies: AppDependencies, orgId: String) {
        self.dependencies = dependencies
        self.orgId = orgId
    }

    /// A previous attempt stopped halfway; sending continues it.
    var isRetry: Bool {
        self.draft != nil
    }

    var canSend: Bool {
        self.selected.isEmpty == false
            && self.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            && self.isSending == false
    }

    func toggle(_ person: UserSummary) {
        if let index = self.selected.firstIndex(of: person) {
            self.selected.remove(at: index)
        } else {
            self.selected.append(person)
        }
    }

    func search() async {
        let term = self.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= 3 else {
            self.results = []
            return
        }
        try? await Task.sleep(for: .milliseconds(300))
        guard Task.isCancelled == false else { return }
        let repository = self.dependencies.userSearchRepository
        let found = await (try? repository.search(query: term, orgId: self.orgId, limit: 20)) ?? []
        self.results = found
    }

    /// Creates the chat, or keeps the draft when a step failed.
    func send() async -> BlubberThread? {
        guard self.canSend else { return nil }
        self.isSending = true
        defer { self.isSending = false }
        let draft = self.draft ?? BlubberPrivateChatDraft(
            participantIds: self.selected.map(\.id),
            message: self.message.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let result = await self.dependencies.blubberConversationService.startPrivateChat(draft, orgId: self.orgId)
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
