//
//  CourseLecturerSearch.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import Foundation
import Observation

/// Lecturer names read so far, by course ID.
struct CourseLecturerNames: Equatable {
    var byCourse: [String: [String]] = [:]
    /// Whether more names are on their way.
    var isLoading = false
}

/// Lecturer names for the course search. Stud.IP lists courses without
/// their lecturers and hands them out one course at a time, so they are
/// read only once someone searches, a few at a time, and kept in memory
/// only.
@Observable
@MainActor
final class CourseLecturerSearch {
    private(set) var names = CourseLecturerNames()

    /// Names of one course; `nil` when they could not be read.
    private let load: @Sendable (_ courseId: String) async -> [String]?
    private let typingPause: Duration
    @ObservationIgnored private var task: Task<Void, Never>?

    private static let minimumQueryLength = 3
    private static let concurrentRequests = 3

    init(
        typingPause: Duration = .milliseconds(400),
        load: @escaping @Sendable (_ courseId: String) async -> [String]?
    ) {
        self.typingPause = typingPause
        self.load = load
    }

    /// Reads the names still missing for `courseIds` once typing `query`
    /// pauses. A newer call replaces a running one; names already read
    /// stay, and a course that failed is asked again. The returned task
    /// ends with the reading; `nil` when there is nothing to read.
    @discardableResult
    func search(_ query: String, in courseIds: [String]) -> Task<Void, Never>? {
        self.task?.cancel()
        self.task = nil
        let missing = courseIds.filter { self.names.byCourse[$0] == nil }
        let length = query.trimmingCharacters(in: .whitespacesAndNewlines).count
        self.names.isLoading = length >= Self.minimumQueryLength && !missing.isEmpty
        guard self.names.isLoading else { return nil }
        let task = Task { [weak self, typingPause] in
            guard await (try? Task.sleep(for: typingPause)) != nil else { return }
            await self?.read(missing)
        }
        self.task = task
        return task
    }

    private func read(_ courseIds: [String]) async {
        var waiting = courseIds[...]
        await withTaskGroup(of: (String, [String]?).self) { [load] group in
            for id in waiting.prefix(Self.concurrentRequests) {
                group.addTask { await (id, load(id)) }
            }
            waiting = waiting.dropFirst(Self.concurrentRequests)
            for await (id, found) in group {
                if let found { self.names.byCourse[id] = found }
                if !Task.isCancelled, let next = waiting.popFirst() {
                    group.addTask { await (next, load(next)) }
                }
            }
        }
        // A cancelled reading leaves the flag to the search that replaced it.
        if !Task.isCancelled { self.names.isLoading = false }
    }
}
