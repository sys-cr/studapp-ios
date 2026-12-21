//
//  ContentReport.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  "Report" for Blubber comments, chats and messages: a mail draft to the
//  institution's support address, or to the app's own support address
//  when the institution names none, written in the user's own mail app. The
//  draft names the content by its Stud.IP id only – no text of the
//  reported message leaves the device unless the user adds it – and the
//  app itself sends nothing.
//

import StudIpCore
import SwiftUI

enum ContentReport {
    /// What is reported; carries the ids the support team looks up.
    enum Subject: Equatable {
        case blubberComment(threadId: String, commentId: String)
        case blubberThread(threadId: String)
        case message(id: String)
        case forumPosting(discussionId: String, postingId: String)

        /// JSON:API paths: unambiguous for the Stud.IP operators, free of
        /// any content.
        var reference: String {
            switch self {
            case let .blubberComment(threadId, commentId):
                "blubber-threads/\(threadId), blubber-comments/\(commentId)"
            case let .blubberThread(threadId):
                "blubber-threads/\(threadId)"
            case let .message(id):
                "messages/\(id)"
            case let .forumPosting(discussionId, postingId):
                "forum-discussions/\(discussionId), forum-postings/\(postingId)"
            }
        }
    }

    /// The prefilled draft; `nil` when the address does not form a URL.
    static func mailtoURL(to address: String, about subject: Subject) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = address
        components.queryItems = [
            URLQueryItem(name: "subject", value: String(localized: "feat.moderation.report.mail.subject")),
            URLQueryItem(
                name: "body",
                value: String(localized: "feat.moderation.report.mail.body \(subject.reference)")
            )
        ]
        return components.url
    }

    /// Recipient of reports: the validated support address of the
    /// signed-in org, else the app's support address
    /// (``ProjectAttribution/supportEmail``), so reporting stays available.
    static func supportAddress(from sessionRepository: any SessionStateRepository) async -> String {
        guard let session = try? await sessionRepository.loadCurrentSession(),
              let snapshot = session.decodeOrgSnapshot()
        else { return self.recipient(institutionAddress: nil) }
        return self.recipient(institutionAddress: OrgSnapshotPresentation.resolve(from: snapshot).supportEmail)
    }

    /// `institutionAddress` (already validated), or the app's support
    /// address when the institution names none.
    static func recipient(institutionAddress: String?) -> String {
        guard let institutionAddress, institutionAddress.isEmpty == false else {
            return ProjectAttribution.current.supportEmail
        }
        return institutionAddress
    }
}

extension View {
    /// Opens the report draft; without a mail app the user learns the
    /// address instead of a silent no-op.
    func contentReportMail(
        _ report: Binding<ContentReportRequest?>
    ) -> some View {
        self.modifier(ContentReportMailModifier(report: report))
    }
}

/// One tap on "Report".
struct ContentReportRequest: Equatable {
    let address: String
    let subject: ContentReport.Subject
}

private struct ContentReportMailModifier: ViewModifier {
    @Binding var report: ContentReportRequest?
    @Environment(\.openURL) private var openURL
    @State private var unreachableAddress: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: self.report) { _, request in
                guard let request else { return }
                self.report = nil
                guard let url = ContentReport.mailtoURL(to: request.address, about: request.subject) else { return }
                self.openURL(url) { accepted in
                    if accepted == false { self.unreachableAddress = request.address }
                }
            }
            .alert(
                "feat.moderation.report.no_mail.title",
                isPresented: Binding(
                    get: { self.unreachableAddress != nil },
                    set: { if $0 == false { self.unreachableAddress = nil } }
                ),
                actions: { Button("common.ok", role: .cancel) {} },
                message: { Text("feat.moderation.report.no_mail.message \(self.unreachableAddress ?? "")") }
            )
    }
}
