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
                    ForEach(self.model.people) { person in
                        StudAppListRow(
                            title: LocalizedStringKey(person.formattedName),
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
                    ForEach(self.model.results) { person in
                        Button {
                            Task { await self.model.invite(person) }
                        } label: {
                            StudAppListRow(
                                title: LocalizedStringKey(person.formattedName),
                                leadingSystemImage: "person.badge.plus",
                                isNavigable: false
                            )
                        }
                        .buttonStyle(.plain)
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
        .alert("feat.blubber.participants.failed", isPresented: self.$model.lastActionFailed) {
            Button("common.ok", role: .cancel) {}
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
    private(set) var people: [UserSummary] = []
    private(set) var results: [UserSummary] = []

    private let dependencies: AppDependencies
    private let threadId: String
    private let orgId: String

    init(dependencies: AppDependencies, threadId: String, orgId: String) {
        self.dependencies = dependencies
        self.threadId = threadId
        self.orgId = orgId
    }

    func load() async {
        let service = self.dependencies.blubberConversationService
        self.people = await (try? service.participants(threadId: self.threadId, orgId: self.orgId)) ?? []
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
        let known = Set(self.people.map(\.id))
        self.results = found.filter { known.contains($0.id) == false }
    }

    func invite(_ person: UserSummary) async {
        let service = self.dependencies.blubberConversationService
        do {
            try await service.addParticipants([person.id], threadId: self.threadId, orgId: self.orgId)
            self.query = ""
            self.results = []
            await self.load()
        } catch {
            self.lastActionFailed = true
        }
    }

    func leave(userId: String) async -> Bool {
        let service = self.dependencies.blubberConversationService
        do {
            try await service.leave(threadId: self.threadId, orgId: self.orgId, userId: userId)
            return true
        } catch {
            self.lastActionFailed = true
            return false
        }
    }
}
