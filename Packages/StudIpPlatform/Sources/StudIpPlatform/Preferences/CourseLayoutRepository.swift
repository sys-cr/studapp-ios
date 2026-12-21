//
//  CourseLayoutRepository.swift
//  StudIpPlatform / Preferences
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Where the arrangement of the course page is kept: one default for all
//  courses, and a deviating one for the courses the person arranged
//  themselves. What a course page shows is
//
//      arrangement(course) = own arrangement of that course ?? default
//
//  so changing the default reaches every course that was never touched,
//  and "apply to all courses" clears the deviations instead of writing
//  the same thing a hundred times.
//
//  `UserDefaults`, scoped to the active organisation like the home
//  layout next door: this is a presentation preference, not domain data,
//  and the page has to lay itself out before any store is up. It does say
//  which courses a person attends and which ones they teach, so it is
//  account data: the keys carry the org and the sign-out removes them
//  (`DeviceTraces`).
//

import Foundation
import StudIpCore

/// Reads and writes the arrangement of the course pages.
///
/// Shared instance, like ``HomeLayoutRepository``: the arrangement is one
/// truth for the whole app, and the sheet, the page and the sign-out all
/// speak to it.
@MainActor
public final class CourseLayoutRepository {
    /// Shared app-wide instance backed by the standard defaults.
    public static let shared = CourseLayoutRepository()

    /// Prefix of the key holding the default arrangement; the org id follows it.
    public static let defaultKeyPrefix = "feat.courses.layout.default.v1."

    /// Prefix of the keys holding one course's own arrangement; org id and
    /// course id follow it.
    public static let courseKeyPrefix = "feat.courses.layout.course.v1."

    /// Posted whenever an arrangement changes, so an open page follows a
    /// change made in the sheet without waiting for the next appearance.
    public static let didChangeNotification = Notification.Name(
        "de.studapp2.open.CourseLayoutRepository.didChange"
    )

    private let defaults: UserDefaults
    private var activeOrgId: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: - Tenant binding

    /// Binds the store to `orgId`; the app's bootstrap and sign-in call it
    /// before the first course page renders.
    public func activate(orgId: String) {
        guard self.activeOrgId != orgId else { return }
        self.activeOrgId = orgId
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    /// Unbinds the store (sign-out). Reads fall back to the app's own
    /// arrangement until the next ``activate(orgId:)``.
    public func deactivate() {
        self.activeOrgId = nil
    }

    // MARK: - Reading

    /// The arrangement that applies to the course: its own if it has one,
    /// else the default, else the app's.
    public func effectiveLayout(courseId: String) -> CourseCardLayout {
        if let key = self.courseKey(courseId), let raw = self.defaults.array(forKey: key) as? [String] {
            return CourseCardLayoutCoding.decode(raw)
        }
        return self.defaultLayout()
    }

    /// The arrangement every course without its own follows.
    public func defaultLayout() -> CourseCardLayout {
        guard let key = self.defaultKey, let raw = self.defaults.array(forKey: key) as? [String] else {
            return .appDefault
        }
        return CourseCardLayoutCoding.decode(raw)
    }

    /// Whether this course deviates from the default.
    public func hasOwnLayout(courseId: String) -> Bool {
        guard let key = self.courseKey(courseId) else { return false }
        return self.defaults.array(forKey: key) != nil
    }

    // MARK: - Writing

    /// Stores `layout` as this course's own arrangement.
    public func saveCourseLayout(_ layout: CourseCardLayout, courseId: String) {
        guard let key = self.courseKey(courseId) else { return }
        self.defaults.set(CourseCardLayoutCoding.encode(layout), forKey: key)
        self.announce()
    }

    /// Makes `layout` the default and drops every course's own
    /// arrangement – the one place where other courses change.
    public func applyToAllCourses(_ layout: CourseCardLayout) {
        guard let key = self.defaultKey else { return }
        self.defaults.set(CourseCardLayoutCoding.encode(layout), forKey: key)
        self.removeCourseKeys()
        self.announce()
    }

    /// Drops this course's own arrangement; it follows the default again.
    public func resetCourse(courseId: String) {
        guard let key = self.courseKey(courseId) else { return }
        self.defaults.removeObject(forKey: key)
        self.announce()
    }

    /// Back to the app's own arrangement: the default and every course's
    /// own arrangement are gone.
    public func resetAll() {
        if let key = self.defaultKey { self.defaults.removeObject(forKey: key) }
        self.removeCourseKeys()
        self.announce()
    }

    /// Drops this tenant's arrangements. Part of the sign-out and of
    /// "delete all local data", so the next institution starts on the
    /// app's own arrangement instead of a stranger's.
    public func clear() {
        self.resetAll()
    }

    // MARK: - Keys

    private var defaultKey: String? {
        guard let orgId = self.activeOrgId else { return nil }
        return Self.defaultKeyPrefix + orgId
    }

    private func courseKey(_ courseId: String) -> String? {
        guard let orgId = self.activeOrgId, courseId.isEmpty == false else { return nil }
        return Self.courseKeyPrefix + orgId + "." + courseId
    }

    /// Every key holding one course's own arrangement for the active org.
    private func removeCourseKeys() {
        guard let orgId = self.activeOrgId else { return }
        let prefix = Self.courseKeyPrefix + orgId + "."
        for key in self.defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            self.defaults.removeObject(forKey: key)
        }
    }

    private func announce() {
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }
}
