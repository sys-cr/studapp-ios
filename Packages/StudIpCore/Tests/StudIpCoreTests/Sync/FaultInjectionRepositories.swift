//
//  FaultInjectionRepositories.swift
//  StudIpCoreTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Dictionary-backed repositories for the fault matrix. Unlike the stubs of
//  the single-service tests they keep every row and print a stable
//  fingerprint, so a run under a fault can be compared with the state
//  before it: a failed pull must neither delete, rewrite nor add a row.
//

import Foundation
@testable import StudIpCore

/// Rows keyed by `orgId|id`, with a fingerprint that ignores insert order.
struct FaultRows<Row> {
    private(set) var storage: [String: Row] = [:]

    subscript(id: String, orgId: String) -> Row? {
        get { self.storage["\(orgId)|\(id)"] }
        set { self.storage["\(orgId)|\(id)"] = newValue }
    }

    func values(where include: (Row) -> Bool) -> [Row] {
        self.storage.sorted { $0.key < $1.key }.map(\.value).filter(include)
    }

    mutating func removeAll(where drop: (Row) -> Bool) {
        self.storage = self.storage.filter { drop($0.value) == false }
    }

    var fingerprint: String {
        self.storage.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "\n")
    }
}

actor FaultMessageRepository: MessageRepository {
    private var rows = FaultRows<Message>()
    var fingerprint: String {
        self.rows.fingerprint
    }

    func upsert(_ message: Message) async throws {
        self.rows[message.id, message.orgId] = message
    }

    func upsertAll(_ messages: [Message]) async throws {
        for message in messages {
            self.rows[message.id, message.orgId] = message
        }
    }

    func reconcileAll(_ messages: [Message], orgId: String) async throws {
        let keep = Set(messages.map(\.id))
        self.rows.removeAll { $0.orgId == orgId && keep.contains($0.id) == false }
        try await self.upsertAll(messages)
    }

    func find(id: String, orgId: String) async throws -> Message? {
        self.rows[id, orgId]
    }

    func all(forOrgId orgId: String) async throws -> [Message] {
        self.rows.values { $0.orgId == orgId }
    }

    func setRead(_ value: Bool, forId id: String, orgId: String) async throws {
        self.rows[id, orgId] = self.rows[id, orgId]?.withIsRead(value)
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.rows.removeAll { $0.orgId == orgId }
    }
}

actor FaultEventRepository: EventRepository {
    private var rows = FaultRows<Event>()
    var fingerprint: String {
        self.rows.fingerprint
    }

    func upsert(_ event: Event) async throws {
        self.rows[event.id, event.orgId] = event
    }

    func upsertAll(_ events: [Event]) async throws {
        for event in events {
            self.rows[event.id, event.orgId] = event
        }
    }

    func reconcileAll(_ events: [Event], orgId: String) async throws {
        let keep = Set(events.map(\.id))
        self.rows.removeAll { $0.orgId == orgId && keep.contains($0.id) == false }
        try await self.upsertAll(events)
    }

    func find(id: String, orgId: String) async throws -> Event? {
        self.rows[id, orgId]
    }

    func all(forOrgId orgId: String) async throws -> [Event] {
        self.rows.values { $0.orgId == orgId }
    }

    func inRange(_ range: ClosedRange<Date>, orgId: String) async throws -> [Event] {
        self.rows.values { $0.orgId == orgId && range.contains($0.start) }
    }

    func forCourse(_ courseId: String, orgId: String) async throws -> [Event] {
        self.rows.values { $0.orgId == orgId && $0.courseId == courseId }
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.rows.removeAll { $0.orgId == orgId }
    }
}

actor FaultAnnouncementRepository: AnnouncementRepository {
    private var rows = FaultRows<Announcement>()
    var fingerprint: String {
        self.rows.fingerprint
    }

    func upsert(_ announcement: Announcement) async throws {
        self.rows[announcement.id, announcement.orgId] = announcement
    }

    func upsertAll(_ announcements: [Announcement]) async throws {
        for announcement in announcements {
            self.rows[announcement.id, announcement.orgId] = announcement
        }
    }

    func reconcileAll(_ announcements: [Announcement], orgId: String) async throws {
        let keep = Set(announcements.map(\.id))
        self.rows.removeAll { $0.orgId == orgId && keep.contains($0.id) == false }
        try await self.upsertAll(announcements)
    }

    func find(id: String, orgId: String) async throws -> Announcement? {
        self.rows[id, orgId]
    }

    func all(forOrgId orgId: String) async throws -> [Announcement] {
        self.rows.values { $0.orgId == orgId }
    }

    func forSeminar(_ seminarId: String, orgId: String) async throws -> [Announcement] {
        self.rows.values { $0.orgId == orgId && $0.seminarId == seminarId }
    }

    func delete(id: String, orgId: String) async throws {
        self.rows[id, orgId] = nil
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.rows.removeAll { $0.orgId == orgId }
    }
}

actor FaultSemesterRepository: SemesterRepository {
    private var rows = FaultRows<Semester>()
    var fingerprint: String {
        self.rows.fingerprint
    }

    func upsert(_ semester: Semester) async throws {
        self.rows[semester.id, semester.orgId] = semester
    }

    func upsertAll(_ semesters: [Semester]) async throws {
        for semester in semesters {
            self.rows[semester.id, semester.orgId] = semester
        }
    }

    func find(id: String, orgId: String) async throws -> Semester? {
        self.rows[id, orgId]
    }

    func all(forOrgId orgId: String) async throws -> [Semester] {
        self.rows.values { $0.orgId == orgId }
    }

    func current(forOrgId orgId: String) async throws -> Semester? {
        self.rows.values { $0.orgId == orgId && $0.isCurrent }.first
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.rows.removeAll { $0.orgId == orgId }
    }
}

actor FaultCourseRepository: CourseRepository {
    private var rows = FaultRows<Course>()
    var fingerprint: String {
        self.rows.fingerprint
    }

    init(_ courses: [Course] = []) {
        for course in courses {
            self.rows[course.id, course.orgId] = course
        }
    }

    func upsert(_ course: Course) async throws {
        self.rows[course.id, course.orgId] = course
    }

    func upsertAll(_ courses: [Course]) async throws {
        for course in courses {
            self.rows[course.id, course.orgId] = course
        }
    }

    func find(id: String, orgId: String) async throws -> Course? {
        self.rows[id, orgId]
    }

    func all(forOrgId orgId: String) async throws -> [Course] {
        self.rows.values { $0.orgId == orgId }
    }

    func forSemester(_ semesterId: String, orgId: String) async throws -> [Course] {
        self.rows.values { $0.orgId == orgId && $0.semesterId == semesterId }
    }

    func replaceAllForSemester(_ semesterId: String, orgId: String, with courses: [Course]) async throws {
        self.rows.removeAll { $0.orgId == orgId && $0.semesterId == semesterId }
        try await self.upsertAll(courses)
    }

    func updateColorGroup(_: Int, id _: String, orgId _: String) async throws {}

    func deleteAll(forOrgId orgId: String) async throws {
        self.rows.removeAll { $0.orgId == orgId }
    }
}

actor FaultFolderRepository: FolderRepository {
    private var rows = FaultRows<Folder>()
    var fingerprint: String {
        self.rows.fingerprint
    }

    func upsert(_ folder: Folder) async throws {
        self.rows[folder.id, folder.orgId] = folder
    }

    func upsertAll(_ folders: [Folder]) async throws {
        for folder in folders {
            self.rows[folder.id, folder.orgId] = folder
        }
    }

    func find(id: String, orgId: String) async throws -> Folder? {
        self.rows[id, orgId]
    }

    func children(ofParent parentId: String, orgId: String) async throws -> [Folder] {
        self.rows.values { $0.orgId == orgId && $0.parentId == parentId }
    }

    func roots(forRangeId rangeId: String, orgId: String) async throws -> [Folder] {
        self.rows.values { $0.orgId == orgId && $0.rangeId == rangeId && $0.parentId == nil }
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.rows.removeAll { $0.orgId == orgId }
    }

    func pruneRange(_ rangeId: String, orgId: String, keepingIds: Set<String>) async throws -> Set<String> {
        let doomed: (Folder) -> Bool = {
            $0.orgId == orgId && $0.rangeId == rangeId && keepingIds.contains($0.id) == false
        }
        let removed = Set(self.rows.values(where: doomed).map(\.id))
        self.rows.removeAll(where: doomed)
        return removed
    }
}

actor FaultFileRefRepository: FileRefRepository {
    private var rows = FaultRows<FileRef>()
    var fingerprint: String {
        self.rows.fingerprint
    }

    func upsert(_ fileRef: FileRef) async throws {
        self.rows[fileRef.id, fileRef.orgId] = fileRef
    }

    func upsertAll(_ fileRefs: [FileRef]) async throws {
        for fileRef in fileRefs {
            self.rows[fileRef.id, fileRef.orgId] = fileRef
        }
    }

    func find(id: String, orgId: String) async throws -> FileRef? {
        self.rows[id, orgId]
    }

    func forFolder(_ folderId: String, orgId: String) async throws -> [FileRef] {
        self.rows.values { $0.orgId == orgId && $0.folderId == folderId }
    }

    /// Deliberately a no-op: the fingerprint must only move when the sync
    /// writes, and opening a file is not part of any fault run.
    func markOpened(id _: String, orgId _: String) async throws {}

    func recentlyOpened(orgId _: String, limit _: Int) async throws -> [FileRef] {
        []
    }

    func recentlyProvided(orgId _: String, limit _: Int) async throws -> [FileRef] {
        []
    }

    func uploadedByMe(userId _: String, orgId _: String, limit _: Int) async throws -> [FileRef] {
        []
    }

    func personalFiles(userId _: String, orgId _: String, limit _: Int) async throws -> [FileRef] {
        []
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.rows.removeAll { $0.orgId == orgId }
    }

    func pruneFolder(_ folderId: String, orgId: String, keepingIds: Set<String>) async throws {
        self.rows.removeAll { $0.orgId == orgId && $0.folderId == folderId && keepingIds.contains($0.id) == false }
    }
}
