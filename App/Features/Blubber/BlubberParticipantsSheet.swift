//
// BlubberParticipantsSheet.swift
// App / Features / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Who takes part in a private chat. People can be invited; the API only
// lets someone remove themselves, so the destructive action is "leave
// the conversation", never "remove that person".
//

import StudIpCore
import StudIpUI
import SwiftUI

struct BlubberParticipantsSheet: View {
    let dependencies: AppDependencies
    let threadId: String
    let orgId: String
    let currentUserId: String
    let onLeft: () -> Void
    let onClose: () -> Void

    @State private var model: BlubberParticipantsModel
    @State private var personToInvite: UserSummary?

    init(
        dependencies: AppDependencies,
        threadId: String,
        orgId: String,
        currentUserId: String,
        onLeft: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.dependencies = dependencies
        self.threadId = threadId
        self.orgId = orgId
        self.currentUserId = currentUserId
        self.onLeft = onLeft
        self.onClose = onClose
        self._model = State(initialValue: BlubberParticipantsModel(
            dependencies: dependencies, threadId: threadId, orgId: orgId
        ))
    }

    var body: some View {
        StudAppFormSheet(title: "feat.blubber.participants.title", onCancel: self.onClose) {
            Form {
                Section {
                    if self.model.loadFailed { self.loadFailure }
                    ForEach(self.model.people) { person in
                        StudAppListRow(
                            verbatimTitle: person.formattedName,
                            subtitle: person.id == self.currentUserId ? "feat.blubber.participants.you" : nil,
                            isNavigable: false
                        )
                    }
                } header: {
                    Text("feat.blubber.participants.header")
                }

                Section {
                    StudAppSearchField(
                        text: self.$model.query,
                        placeholder: "feat.blubber.new_chat.search",
                        clearA11yLabel: "feat.blubber.new_chat.search.clear"
                    )
                    if self.model.searchFailed { BlubberSearchFailedNote() }
                    ForEach(self.model.results) { person in
                        Button {
                            self.personToInvite = person
                        } label: {
                            StudAppListRow(
                                verbatimTitle: person.formattedName,
                                leadingSystemImage: "person.badge.plus",
                                isNavigable: false
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(self.model.isInviting)
                    }
                } header: {
                    Text("feat.blubber.participants.invite")
                }

                Section {
                    Button(role: .destructive) {
                        self.model.confirmingLeave = true
                    } label: {
                        Label("feat.blubber.participants.leave", systemImage: "rectangle.portrait.and.arrow.right")
                            .foregroundStyle(StudAppColor.dangerOnSurface)
                    }
                } footer: {
                    Text("feat.blubber.participants.leave.footer")
                }
            }
        }
        .task { await self.model.load() }
        .task(id: self.model.query) { await self.model.search() }
        .confirmationDialog(
            "feat.blubber.participants.leave.title",
            isPresented: self.$model.confirmingLeave,
            titleVisibility: .visible,
            actions: {
                Button("feat.blubber.participants.leave.confirm", role: .destructive) {
                    Task {
                        if await self.model.leave(userId: self.currentUserId) { self.onLeft() }
                    }
                }
                Button("common.cancel", role: .cancel) {}
            },
            message: { Text("feat.blubber.participants.leave.message") }
        )
        .confirmationDialog(
            "feat.blubber.participants.invite.title \(self.personToInvite?.formattedName ?? "")",
            isPresented: Binding(
                get: { self.personToInvite != nil },
                set: { if $0 == false { self.personToInvite = nil } }
            ),
            titleVisibility: .visible,
            presenting: self.personToInvite,
            actions: { person in
                Button("feat.blubber.participants.invite") {
                    Task { await self.model.invite(person) }
                }
                Button("common.cancel", role: .cancel) {}
            },
            message: { _ in Text("feat.blubber.participants.invite.message") }
        )
        .alert("feat.blubber.participants.failed", isPresented: self.$model.lastActionFailed) {
            Button("common.ok", role: .cancel) {}
        }
    }

    private var loadFailure: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("feat.courses.participants.error.message")
                .foregroundStyle(StudAppColor.textSecondary)
            Button("feat.courses.participants.retry") {
                Task { await self.model.load() }
            }
            .frame(minHeight: HitTarget.minimum)
        }
    }
}

/// Participant list, invitations and leaving.
@Observable
@MainActor
final class BlubberParticipantsModel {
    var query = ""
    var confirmingLeave = false
    var lastActionFailed = false
    /// The participants could not be read; ``people`` keeps what was known.
    private(set) var loadFailed = false
    private(set) var isInviting = false
    private(set) var people: [UserSummary] = []
    private(set) var results: [UserSummary] = []
    /// The last people search got no answer.
    private(set) var searchFailed = false

    private let conversationService: BlubberConversationService
    private let userSearchRepository: any UserSearchRepository
    private let threadId: String
    private let orgId: String

    convenience init(dependencies: AppDependencies, threadId: String, orgId: String) {
        self.init(
            conversationService: dependencies.blubberConversationService,
            userSearchRepository: dependencies.userSearchRepository,
            threadId: threadId,
            orgId: orgId
        )
    }

    init(
        conversationService: BlubberConversationService,
        userSearchRepository: any UserSearchRepository,
        threadId: String,
        orgId: String
    ) {
        self.conversationService = conversationService
        self.userSearchRepository = userSearchRepository
        self.threadId = threadId
        self.orgId = orgId
    }

    func load() async {
        do {
            self.people = try await self.conversationService.participants(
                threadId: self.threadId, orgId: self.orgId
            )
            self.loadFailed = false
        } catch {
            guard Task.isCancelled == false else { return }
            self.loadFailed = true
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
        let known = Set(self.people.map(\.id))
        self.results = (found ?? []).filter { known.contains($0.id) == false }
    }

    func invite(_ person: UserSummary) async {
        guard self.isInviting == false else { return }
        self.isInviting = true
        defer { self.isInviting = false }
        do {
            try await self.conversationService.addParticipants([person.id], threadId: self.threadId, orgId: self.orgId)
            self.query = ""
            self.results = []
            await self.load()
        } catch {
            self.lastActionFailed = true
        }
    }

    func leave(userId: String) async -> Bool {
        guard userId.isEmpty == false else {
            self.lastActionFailed = true
            return false
        }
        do {
            try await self.conversationService.leave(threadId: self.threadId, orgId: self.orgId, userId: userId)
            return true
        } catch {
            self.lastActionFailed = true
            return false
        }
    }
}
