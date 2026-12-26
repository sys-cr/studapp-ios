//
//  SessionDrafts.swift
//  App / Shared / Composer
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import StudIpCore

/// Text typed under a chat or discussion and not sent yet, kept while the
/// person looks at something else. In memory only; signing out drops it.
@MainActor
final class SessionDrafts<Draft> {
    private let sessionEpoch: SessionEpoch
    private var epoch: SessionEpoch.Token
    private var drafts: [String: Draft] = [:]

    init(sessionEpoch: SessionEpoch = .shared) {
        self.sessionEpoch = sessionEpoch
        self.epoch = sessionEpoch.current
    }

    /// The draft for the chat or discussion `id`; setting `nil` drops it.
    subscript(id: String, orgId orgId: String) -> Draft? {
        get {
            self.dropAfterSignOut()
            return self.drafts["\(orgId)|\(id)"]
        }
        set {
            self.dropAfterSignOut()
            self.drafts["\(orgId)|\(id)"] = newValue
        }
    }

    private func dropAfterSignOut() {
        guard self.sessionEpoch.isCurrent(self.epoch) == false else { return }
        self.epoch = self.sessionEpoch.current
        self.drafts = [:]
    }
}

/// The drafts the app's screens share.
@MainActor
enum UnsentDrafts {
    static let blubber = SessionDrafts<String>()
    static let forum = SessionDrafts<ForumReplyDraft>()
}
