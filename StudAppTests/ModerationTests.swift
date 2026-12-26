//
//  ModerationTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  "Report" and "Hide person" (App Store guideline 1.2): the local hide
//  list, its removal at sign-out, the report draft, and the filters in the
//  message list.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class ModerationTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suiteName = "moderation-tests"

    override func setUp() async throws {
        self.defaults = UserDefaults(suiteName: self.suiteName)
        self.defaults.removePersistentDomain(forName: self.suiteName)
    }

    override func tearDown() async throws {
        self.defaults.removePersistentDomain(forName: self.suiteName)
        HiddenAuthorsStore.unhide(id: "u-hidden", orgId: "moderation-org")
    }

    // MARK: - Store

    func test_hideAndUnhide_arePerOrg() {
        HiddenAuthorsStore.hide(id: "u1", name: "Ada", orgId: "org1", defaults: self.defaults)
        HiddenAuthorsStore.hide(id: "u2", name: nil, orgId: "org1", defaults: self.defaults)

        XCTAssertEqual(HiddenAuthorsStore.hiddenIds(forOrgId: "org1", defaults: self.defaults), ["u1", "u2"])
        XCTAssertTrue(HiddenAuthorsStore.all(forOrgId: "org2", defaults: self.defaults).isEmpty)

        HiddenAuthorsStore.unhide(id: "u1", orgId: "org1", defaults: self.defaults)
        XCTAssertEqual(HiddenAuthorsStore.hiddenIds(forOrgId: "org1", defaults: self.defaults), ["u2"])
    }

    func test_hidingTwice_keepsOneEntry() {
        HiddenAuthorsStore.hide(id: "u1", name: "Ada", orgId: "org1", defaults: self.defaults)
        HiddenAuthorsStore.hide(id: "u1", name: "Ada L.", orgId: "org1", defaults: self.defaults)

        let all = HiddenAuthorsStore.all(forOrgId: "org1", defaults: self.defaults)
        XCTAssertEqual(all.map(\.name), ["Ada L."])
    }

    func test_withoutHiddenActors_dropsActivitiesOfHiddenPeople() {
        HiddenAuthorsStore.hide(id: "u1", name: "Ada", orgId: "org1", defaults: self.defaults)
        let date = Date(timeIntervalSince1970: 1_792_480_500)
        let activities = [
            Activity(id: "a1", courseId: "c1", activityType: "message", mkdate: date, actorId: "u1"),
            Activity(id: "a2", courseId: "c1", activityType: "documents", mkdate: date, actorId: "u2"),
            Activity(id: "a3", courseId: nil, activityType: "news", mkdate: date, actorId: nil)
        ]

        let kept = HiddenAuthorsStore.withoutHiddenActors(activities, orgId: "org1", defaults: self.defaults)
        XCTAssertEqual(kept.map(\.id), ["a2", "a3"])
        let otherOrg = HiddenAuthorsStore.withoutHiddenActors(activities, orgId: "org2", defaults: self.defaults)
        XCTAssertEqual(otherOrg.map(\.id), ["a1", "a2", "a3"])
    }

    func test_homeMessagesTile_leavesOutHiddenSenders() {
        let messages = [
            Self.message(id: "m1", sender: "u-hidden", isRead: false),
            Self.message(id: "m2", sender: "u-peer", isRead: false),
            Self.message(id: "m3", sender: "me", isRead: false),
            Self.message(id: "m4", sender: "u-peer", isRead: true)
        ]
        let unread = HomeCoverViewModel.unreadInbox(messages, currentUserId: "me", hiddenSenderIds: ["u-hidden"])
        XCTAssertEqual(unread.map(\.id), ["m2"])
    }

    /// The hide list says whom the user avoids; sign-out must remove it
    /// with the other per-tenant entries.
    func test_storeKeys_areClearedBySignOut() {
        let key = HiddenAuthorsStore.storageKey(forOrgId: "org1")
        XCTAssertTrue(
            DeviceTraces.tenantKeyPrefixes.contains { key.hasPrefix($0) },
            "\(HiddenAuthorsStore.keyPrefix) is missing from DeviceTraces.tenantKeyPrefixes"
        )
        HiddenAuthorsStore.hide(id: "u1", name: "Ada", orgId: "org1", defaults: self.defaults)
        DeviceTraces.removeTenantKeys(from: self.defaults)
        XCTAssertTrue(HiddenAuthorsStore.all(forOrgId: "org1", defaults: self.defaults).isEmpty)
    }

    // MARK: - Report draft

    func test_reportDraft_namesTheContentByIdOnly() throws {
        let url = try XCTUnwrap(ContentReport.mailtoURL(
            to: .init(address: "support@uni.example"),
            about: .blubberComment(threadId: "t-1", commentId: "c-9")
        ))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.scheme, "mailto")
        XCTAssertEqual(components.path, "support@uni.example")
        let body = try XCTUnwrap(components.queryItems?.first { $0.name == "body" }?.value)
        XCTAssertTrue(body.contains("blubber-threads/t-1, blubber-comments/c-9"))
        XCTAssertFalse(body.contains("Stud.App"), "a report to the institution need not name it")
        XCTAssertNotNil(components.queryItems?.first { $0.name == "subject" }?.value)
    }

    /// Reporting stays available when the institution names no support
    /// address: the draft then goes to the app's own support.
    func test_reportRecipient_fallsBackToTheAppSupport() async {
        XCTAssertEqual(
            ContentReport.recipient(organization: Self.organization(supportEmail: "support@uni.example")),
            .init(address: "support@uni.example")
        )
        for unusable in [nil, "", "no address"] {
            XCTAssertEqual(
                ContentReport.recipient(organization: Self.organization(supportEmail: unusable)),
                .init(address: "support@studapp2.de", siteWithoutAddress: "Uni Musterstadt (studip.uni.example)")
            )
        }
        let withoutSession = await ContentReport.recipient(from: NoSessionRepository())
        XCTAssertEqual(withoutSession, .init(address: ProjectAttribution.current.supportEmail))
    }

    /// The ids say nothing about where they come from, so the draft to the
    /// app's support names the institution.
    func test_reportDraft_toTheFallback_namesContentAndInstitution() throws {
        let url = try XCTUnwrap(ContentReport.mailtoURL(
            to: ContentReport.recipient(organization: Self.organization(supportEmail: nil)),
            about: .message(id: "m-1")
        ))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.path, "support@studapp2.de")
        XCTAssertEqual(Set(components.queryItems?.map(\.name) ?? []), ["subject", "body"])
        let body = try XCTUnwrap(components.queryItems?.first { $0.name == "body" }?.value)
        XCTAssertTrue(body.contains("messages/m-1"))
        XCTAssertTrue(body.contains("Uni Musterstadt (studip.uni.example)"))
    }

    private static func organization(supportEmail: String?) -> Organization {
        let base = URL(string: "https://studip.uni.example/jsonapi.php/v1/")!
        return Organization(
            id: "uni.example", title: "Uni Musterstadt", shortTitle: "Uni",
            jsonApiBaseUrl: base, oauth2AuthorizeUrl: base, oauth2TokenUrl: base,
            oauth2ClientId: "probe", oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"], studipVersion: "6.0", features: [], supportEmail: supportEmail
        )
    }

    func test_messageReference() {
        XCTAssertEqual(ContentReport.Subject.message(id: "m-1").reference, "messages/m-1")
        XCTAssertEqual(ContentReport.Subject.blubberThread(threadId: "t-1").reference, "blubber-threads/t-1")
    }

    // MARK: - Messages

    func test_hiddenSender_leavesListsAndCounts_ownMessagesStay() {
        let viewModel = MessagesViewModel(
            initialState: .loaded([
                Self.message(id: "m1", sender: "u-hidden", isRead: false),
                Self.message(id: "m2", sender: "u-other", isRead: false),
                Self.message(id: "m3", sender: "me", isRead: true)
            ]),
            currentUserId: "me",
            selectedFilter: .inbox
        )
        XCTAssertEqual(viewModel.unreadInboxCount, 2)

        viewModel.hideSender(of: Self.message(id: "m1", sender: "u-hidden", isRead: false, senderName: "Kim Beispiel"))
        XCTAssertEqual(HiddenAuthorsStore.all(forOrgId: "moderation-org").first?.name, "Kim Beispiel")

        guard case let .loaded(inbox) = viewModel.filteredViewState else { return XCTFail("not loaded") }
        XCTAssertEqual(inbox.map(\.id), ["m2"])
        XCTAssertEqual(viewModel.unreadInboxCount, 1)
        viewModel.selectedFilter = .sent
        guard case let .loaded(sent) = viewModel.filteredViewState else { return XCTFail("not loaded") }
        XCTAssertEqual(sent.map(\.id), ["m3"])
    }

    func test_ownMessage_offersNeitherReportNorHide() {
        let viewModel = MessagesViewModel(initialState: .loaded([]), currentUserId: "me")
        XCTAssertFalse(viewModel.isForeign(Self.message(id: "m1", sender: "me", isRead: true)))
        XCTAssertFalse(viewModel.isForeign(Self.message(id: "m2", sender: nil, isRead: true)))
        XCTAssertTrue(viewModel.isForeign(Self.message(id: "m3", sender: "u-other", isRead: true)))
        // No draft before the recipient is loaded.
        XCTAssertNil(viewModel.reportRequest(for: Self.message(id: "m3", sender: "u-other", isRead: true)))
    }

    /// Without the own id nothing tells own messages from others.
    func test_unknownOwnUser_offersNothingAndCountsNothing() {
        let foreign = Self.message(id: "m1", sender: "u-other", isRead: false)
        let viewModel = MessagesViewModel(initialState: .loaded([foreign]))
        XCTAssertFalse(viewModel.isForeign(foreign))
        XCTAssertFalse(viewModel.canReply(to: foreign))
        XCTAssertEqual(viewModel.unreadInboxCount, 0)
    }

    private static func message(
        id: String, sender: String?, isRead: Bool, senderName: String? = nil
    ) -> Message {
        Message(
            id: id,
            orgId: "moderation-org",
            subject: "S",
            bodyHtml: "",
            bodyPlain: "",
            senderId: sender,
            senderName: senderName,
            isRead: isRead,
            mkdate: Date(),
            chdate: Date()
        )
    }
}

private actor NoSessionRepository: SessionStateRepository {
    func loadCurrentSession() async throws -> SessionState? {
        nil
    }

    func save(_: SessionState) async throws {}
    func updateLastForegroundAt(_: Date) async throws {}
    func updateLastBackgroundedAt(_: Date) async throws {}
    func updateLastSessionDidShowHomeAt(_: Date) async throws {}
    func clearCurrentSession() async throws {}
}
