//
//  CourseColorChoices.swift
//  StudIpPlatform / Preferences
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Courses whose colour the person chose in the app, per institution. The
//  colour itself lives in the course store; this only tells the colour
//  sync to leave those courses alone. Wiped with the rest of the tenant's
//  preferences on logout and "delete all local data".
//

import Foundation
import StudIpCore

public struct CourseColorChoices: Sendable {
    private static let keyPrefix = "courses.color_choice.v1."

    /// `UserDefaults` is thread-safe but not marked `Sendable`; this store is a
    /// value type that only reads and writes through it.
    private nonisolated(unsafe) let defaults: UserDefaults

    /// Creates the store on `defaults` (the standard store unless a test
    /// passes its own).
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Remembers that the person chose the colour of `courseId`.
    public func record(courseId: String, orgId: String) {
        var ids = Set(self.defaults.stringArray(forKey: Self.keyPrefix + orgId) ?? [])
        ids.insert(courseId)
        self.defaults.set(ids.sorted(), forKey: Self.keyPrefix + orgId)
    }

    /// `true` when the person chose the colour of `courseId`.
    public func isChosen(courseId: String, orgId: String) -> Bool {
        (self.defaults.stringArray(forKey: Self.keyPrefix + orgId) ?? []).contains(courseId)
    }

    /// Takes the person's Stud.IP colour group per course (from the
    /// app-connect calendar route) into the course store. A colour the
    /// person chose in the app stays; courses not in the store are left for
    /// the course sync. Nothing is written to Stud.IP.
    public func applyServerGroups(
        _ groups: [String: Int],
        orgId: String,
        courseRepository: any CourseRepository
    ) async {
        for (courseId, group) in groups where self.isChosen(courseId: courseId, orgId: orgId) == false {
            guard let course = try? await courseRepository.find(id: courseId, orgId: orgId),
                  course.colorGroup != group else { continue }
            try? await courseRepository.updateColorGroup(group, id: courseId, orgId: orgId)
        }
    }

    /// Forgets every choice of every institution.
    public func clearAll() {
        for key in self.defaults.dictionaryRepresentation().keys where key.hasPrefix(Self.keyPrefix) {
            self.defaults.removeObject(forKey: key)
        }
    }
}
