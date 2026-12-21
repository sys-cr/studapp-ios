//
//  AnnouncementEditingTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Editing and deleting an announcement as a lecturer: composer prefill,
//  what a save sends, the error paths (draft kept, retry, 403, 404), the
//  delete flow, and how the course's list follows.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class AnnouncementEditingTests: XCTestCase {
    private var remote: StubLecturerRemote!
    private var cache: MemoryAnnouncementCache!
    private var editor: LecturerAnnouncementEditor!

    override func setUp() async throws {
        try await super.setUp()
        self.remote = StubLecturerRemote()
        self.cache = MemoryAnnouncementCache()
        self.editor = LecturerAnnouncementEditor(remote: self.remote, cache: self.cache)
        try await self.cache.upsert(Self.cached)
    }

    // MARK: - Fixtures

    private static let cached = Announcement(
        id: "n1", orgId: "org", seminarId: "c1", topic: "Ausfall (Cache)",
        bodyHtml: "Text", bodyPlain: "Text aus dem Cache",
        mkdate: Date(timeIntervalSince1970: 0), chdate: Date(timeIntervalSince1970: 0),
        expire: Date(timeIntervalSince1970: 1_793_833_200)
    )

    private static let stored = EditableAnnouncement(
        id: "n1", title: "Ausfall", content: "Liebe Studierende,\n\ndie Sitzung entfällt.",
        publicationStart: "2026-10-22T00:00:00+02:00", publicationEnd: "2026-11-06T00:00:00+01:00"
    )

    private func makeComposer() -> LecturerComposerViewModel {
        LecturerComposerViewModel(
            editing: Self.cached, courseId: "c1", courseTitle: "Algorithmen", orgId: "org", editor: self.editor
        )
    }

    private func loadedComposer() async -> LecturerComposerViewModel {
        await self.remote.setLoad(.success(Self.stored))
        let composer = self.makeComposer()
        await composer.prepareForEditing()
        return composer
    }

    // MARK: - Prefill

    func test_editMode_opensOnTheCacheWhileLoading() {
        let composer = self.makeComposer()

        XCTAssertEqual(composer.sendState, .loading)
        XCTAssertEqual(composer.subject, "Ausfall (Cache)")
        XCTAssertFalse(composer.canSend, "nothing can be saved before the stored text arrived")
        XCTAssertEqual(composer.copy.titleKey.key, "feat.courses.lecturer_composer.edit.title")
        XCTAssertEqual(composer.copy.sendButtonKey.key, "feat.courses.lecturer_composer.edit.save")
    }

    func test_prepare_prefillsTheStoredTitleBodyAndLastVisibleDay() async throws {
        let composer = await self.loadedComposer()

        XCTAssertEqual(composer.sendState, .editing)
        XCTAssertEqual(composer.subject, "Ausfall")
        XCTAssertEqual(composer.body, "Liebe Studierende,\n\ndie Sitzung entfällt.")
        XCTAssertFalse(composer.bodyIsRichText)
        let day = try XCTUnwrap(composer.expiresAt)
        XCTAssertEqual(day, Self.stored.lastVisibleDay)
        XCTAssertFalse(composer.hasUnsavedText)
        XCTAssertFalse(composer.canSend, "an unchanged announcement has nothing to save")
    }

    func test_prepare_htmlBody_showsItsTextAndTheFormattingHint() async {
        await self.remote.setLoad(.success(EditableAnnouncement(
            id: "n1", title: "T", content: "<!--HTML--><p>Erster</p><p>Zweiter</p>",
            publicationStart: Self.stored.publicationStart, publicationEnd: Self.stored.publicationEnd
        )))
        let composer = self.makeComposer()
        await composer.prepareForEditing()

        XCTAssertEqual(composer.body, "Erster\nZweiter")
        XCTAssertTrue(composer.bodyIsRichText)
    }

    // MARK: - Save

    func test_save_sendsOnlyTheChangedTitle() async throws {
        let composer = await self.loadedComposer()
        await self.remote.setUpdate(.success(Self.resource(title: "Ausfall am Dienstag")))
        composer.subject = "  Ausfall am Dienstag "

        XCTAssertTrue(composer.canSend)
        await composer.send()

        let updates = await self.remote.updates
        let sent = try XCTUnwrap(updates.first)
        XCTAssertEqual(sent.title, "Ausfall am Dienstag")
        XCTAssertNil(sent.body, "an untouched body is left out")
        XCTAssertNil(sent.lastVisibleDay, "an untouched date keeps the stored end")
        XCTAssertEqual(sent.original, Self.stored)
        XCTAssertEqual(composer.sendState, .sentSuccess(recipientCount: 1))
        XCTAssertEqual(composer.editing?.saved?.topic, "Ausfall am Dienstag")
        let cachedTopic = try await self.cache.find(id: "n1", orgId: "org")?.topic
        XCTAssertEqual(cachedTopic, "Ausfall am Dienstag")
    }

    func test_save_sendsAChangedBodyAndDay() async throws {
        let composer = await self.loadedComposer()
        await self.remote.setUpdate(.success(Self.resource(title: "Ausfall")))
        let later = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 3, to: XCTUnwrap(composer.expiresAt)))
        composer.body = "Neuer Text"
        composer.expiresAt = later

        await composer.send()

        let updates = await self.remote.updates
        let sent = try XCTUnwrap(updates.first)
        XCTAssertNil(sent.title)
        XCTAssertEqual(sent.body, "Neuer Text")
        XCTAssertEqual(sent.lastVisibleDay, later)
    }

    func test_changedDateAlone_countsAsUnsaved() async throws {
        let composer = await self.loadedComposer()
        let stored = try XCTUnwrap(composer.expiresAt)
        composer.expiresAt = Calendar.current.date(byAdding: .day, value: 1, to: stored)

        XCTAssertTrue(composer.hasUnsavedText, "leaving now asks before discarding")
        XCTAssertTrue(composer.canSend)
    }

    // MARK: - Errors

    func test_save_forbidden_keepsTheDraftAndOffersNoRetry() async {
        let composer = await self.loadedComposer()
        await self.remote.setUpdate(.failure(.notALecturer))
        composer.subject = "Geändert"

        await composer.send()

        XCTAssertEqual(
            composer.sendState,
            .failed(messageKey: "feat.courses.lecturer_composer.edit.error.forbidden", partialDelivered: nil)
        )
        XCTAssertFalse(composer.failureIsRetryable)
        XCTAssertEqual(composer.subject, "Geändert")
        composer.dismissError()
        XCTAssertEqual(composer.sendState, .editing)
        XCTAssertTrue(composer.canSend, "the draft can still be sent again by hand")
    }

    func test_save_offline_isRetryable_andRetrySaves() async {
        let composer = await self.loadedComposer()
        await self.remote.setUpdate(.failure(.network(underlyingDescription: "offline")))
        composer.subject = "Geändert"

        await composer.send()

        XCTAssertEqual(
            composer.sendState,
            .failed(messageKey: "feat.courses.lecturer_composer.edit.error.network", partialDelivered: nil)
        )
        XCTAssertTrue(composer.failureIsRetryable)
        XCTAssertEqual(composer.subject, "Geändert")

        await self.remote.setUpdate(.success(Self.resource(title: "Geändert")))
        await composer.retry()

        XCTAssertEqual(composer.sendState, .sentSuccess(recipientCount: 1))
        let attempts = await self.remote.updates.count
        XCTAssertEqual(attempts, 2)
    }

    func test_save_notFound_marksItRemovedAndDropsTheCache() async throws {
        let composer = await self.loadedComposer()
        await self.remote.setUpdate(.failure(.notFound))
        composer.subject = "Geändert"

        await composer.send()

        XCTAssertEqual(
            composer.sendState,
            .failed(messageKey: "feat.courses.lecturer_composer.edit.error.removed", partialDelivered: nil)
        )
        XCTAssertEqual(composer.editing?.isRemoved, true)
        XCTAssertEqual(composer.subject, "Geändert", "the text stays to be copied")
        composer.dismissError()
        XCTAssertFalse(composer.canSend)
        let cached = try await self.cache.find(id: "n1", orgId: "org")
        XCTAssertNil(cached)
    }

    func test_load_offline_canBeRetried() async {
        await self.remote.setLoad(.failure(.network(underlyingDescription: "offline")))
        let composer = self.makeComposer()

        await composer.prepareForEditing()

        XCTAssertTrue(composer.failureIsRetryable)
        XCTAssertEqual(composer.errorTitleKey.key, "feat.courses.lecturer_composer.edit.error.load_title")

        await self.remote.setLoad(.success(Self.stored))
        await composer.retry()

        XCTAssertEqual(composer.sendState, .editing)
        XCTAssertEqual(composer.subject, "Ausfall")
    }

    func test_errorMapping() {
        typealias VM = LecturerComposerViewModel
        XCTAssertEqual(VM.editFailure(for: LecturerCommunicationError.notALecturer), .forbidden)
        XCTAssertEqual(VM.editFailure(for: LecturerCommunicationError.notFound), .notFound)
        XCTAssertEqual(VM.editFailure(for: LecturerCommunicationError.invalidInput), .invalid)
        XCTAssertEqual(VM.editFailure(for: LecturerCommunicationError.rateLimited), .network)
        XCTAssertEqual(VM.editFailure(for: URLError(.timedOut)), .network)
    }

    // MARK: - Delete and list

    private func makeActions() -> (AnnouncementActionsModel, () -> [AnnouncementChange]) {
        let model = AnnouncementActionsModel(context: AnnouncementEditingContext(
            editor: self.editor, orgId: "org", courseId: "c1", courseTitle: "Algorithmen"
        ))
        var changes: [AnnouncementChange] = []
        model.onChange = { changes.append($0) }
        return (model, { changes })
    }

    func test_delete_reportsTheRemovalAndClearsTheCache() async throws {
        let (model, changes) = self.makeActions()
        model.requestDelete(Self.cached)
        XCTAssertEqual(model.pendingDelete, Self.cached)

        let deleted = await model.delete(Self.cached)

        XCTAssertTrue(deleted)
        XCTAssertNil(model.pendingDelete)
        XCTAssertEqual(changes(), [.deleted(id: "n1")])
        let cached = try await self.cache.find(id: "n1", orgId: "org")
        XCTAssertNil(cached)
    }

    func test_delete_forbidden_saysNoPermissionAndKeepsTheAnnouncement() async throws {
        await self.remote.setDelete(.failure(.notALecturer))
        let (model, changes) = self.makeActions()

        let deleted = await model.delete(Self.cached)

        XCTAssertFalse(deleted)
        XCTAssertEqual(model.deleteFailure?.messageKey, "feat.announcements.manage.delete.error.forbidden")
        XCTAssertEqual(model.deleteFailure?.isRetryable, false)
        XCTAssertTrue(changes().isEmpty)
        let cached = try await self.cache.find(id: "n1", orgId: "org")
        XCTAssertNotNil(cached)
    }

    func test_delete_offline_offersRetry() async {
        await self.remote.setDelete(.failure(.network(underlyingDescription: "offline")))
        let (model, _) = self.makeActions()

        _ = await model.delete(Self.cached)

        XCTAssertEqual(model.deleteFailure?.messageKey, "feat.announcements.manage.delete.error.network")
        XCTAssertEqual(model.deleteFailure?.isRetryable, true)
    }

    func test_delete_alreadyGone_countsAsDeleted() async {
        await self.remote.setDelete(.failure(.notFound))
        let (model, changes) = self.makeActions()

        let deleted = await model.delete(Self.cached)

        XCTAssertTrue(deleted)
        XCTAssertEqual(changes(), [.deleted(id: "n1")])
    }

    func test_closingAfterSave_reportsTheUpdate() async {
        let (model, changes) = self.makeActions()
        await self.remote.setLoad(.success(Self.stored))
        await self.remote.setUpdate(.success(Self.resource(title: "Neu")))
        model.edit(Self.cached)
        guard let composer = model.composer else { return XCTFail("edit opens the composer") }
        await composer.prepareForEditing()
        composer.subject = "Neu"
        await composer.send()

        model.composerClosed(composer)

        XCTAssertNil(model.composer)
        guard case let .updated(saved)? = changes().first else { return XCTFail("expected an update") }
        XCTAssertEqual(saved.topic, "Neu")
    }

    func test_courseList_followsEditsAndDeletes() {
        let older = Announcement(
            id: "n0", orgId: "org", topic: "Alt", bodyHtml: "", bodyPlain: "",
            mkdate: Date(timeIntervalSince1970: -10), chdate: Date(timeIntervalSince1970: -10)
        )
        let list = [Self.cached, older]
        let edited = Announcement(
            id: "n1", orgId: "org", topic: "Neu", bodyHtml: "", bodyPlain: "",
            mkdate: Self.cached.mkdate, chdate: Date()
        )

        let afterEdit = CourseDetailViewModel.applying(.updated(edited), to: list)
        XCTAssertEqual(afterEdit.map(\.topic), ["Neu", "Alt"])

        let afterDelete = CourseDetailViewModel.applying(.deleted(id: "n1"), to: afterEdit)
        XCTAssertEqual(afterDelete.map(\.id), ["n0"])
    }

    private static func resource(title: String) -> AnnouncementResource {
        AnnouncementResource(
            id: "n1", topic: title, body: "Liebe Studierende,\n\ndie Sitzung entfällt.",
            mkdate: Date(timeIntervalSince1970: 0), chdate: Date(), expire: Date(timeIntervalSince1970: 1_793_833_200)
        )
    }
}

// MARK: - Test doubles

private actor StubLecturerRemote: LecturerCommunicationRepository {
    private var load: Result<EditableAnnouncement, LecturerCommunicationError> = .failure(.notFound)
    private var update: Result<AnnouncementResource, LecturerCommunicationError> = .failure(.notFound)
    private var delete: Result<Void, LecturerCommunicationError> = .success(())
    private(set) var updates: [LecturerAnnouncementUpdate] = []

    func setLoad(_ result: Result<EditableAnnouncement, LecturerCommunicationError>) {
        self.load = result
    }

    func setUpdate(_ result: Result<AnnouncementResource, LecturerCommunicationError>) {
        self.update = result
    }

    func setDelete(_ result: Result<Void, LecturerCommunicationError>) {
        self.delete = result
    }

    func announcementForEditing(id _: String, orgId _: String) async throws -> EditableAnnouncement {
        try self.load.get()
    }

    func updateAnnouncement(_ update: LecturerAnnouncementUpdate) async throws -> AnnouncementResource {
        self.updates.append(update)
        return try self.update.get()
    }

    func deleteAnnouncement(id _: String, orgId _: String) async throws {
        try self.delete.get()
    }

    func sendMassMail(_: LecturerMassMailInput) async throws -> LecturerSendResult {
        LecturerSendResult(recipientCount: 0, createdResourceId: nil)
    }

    func sendAnnouncement(_: LecturerAnnouncementInput) async throws -> LecturerSendResult {
        LecturerSendResult(recipientCount: 1, createdResourceId: nil)
    }

    func courseMembers(courseId _: String, orgId _: String) async throws -> [CourseMember] {
        []
    }
}

private actor MemoryAnnouncementCache: AnnouncementRepository {
    private var rows: [String: Announcement] = [:]

    func upsert(_ announcement: Announcement) async throws {
        self.rows[announcement.id] = announcement
    }

    func upsertAll(_ announcements: [Announcement]) async throws {
        for announcement in announcements {
            self.rows[announcement.id] = announcement
        }
    }

    func reconcileAll(_ announcements: [Announcement], orgId _: String) async throws {
        self.rows = Dictionary(uniqueKeysWithValues: announcements.map { ($0.id, $0) })
    }

    func find(id: String, orgId: String) async throws -> Announcement? {
        self.rows[id].flatMap { $0.orgId == orgId ? $0 : nil }
    }

    func all(forOrgId orgId: String) async throws -> [Announcement] {
        self.rows.values.filter { $0.orgId == orgId }
    }

    func forSeminar(_ seminarId: String, orgId: String) async throws -> [Announcement] {
        self.rows.values.filter { $0.orgId == orgId && $0.courseIds.contains(seminarId) }
    }

    func delete(id: String, orgId _: String) async throws {
        self.rows[id] = nil
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.rows = self.rows.filter { $0.value.orgId != orgId }
    }
}
