//
//  Activity.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  One entry of the Stud.IP activity stream, reduced to what a "something
//  new happened" notification needs. The stream also carries a title and
//  an HTML body naming people, files and posts; neither is kept, so neither
//  can reach the lock screen or a log.
//

import Foundation

/// An entry of the Stud.IP activity stream (`type = "activities"`).
public struct Activity: Sendable, Equatable, Identifiable {
    /// Stud.IP activity ID.
    public let id: String

    /// The course the activity happened in; `nil` for activities in an
    /// institute, a user or the system context (e.g. a received message).
    public let courseId: String?

    /// The providing tool in lower case – `documents`, `courseware`,
    /// `forum`, `news`, `message`, `participants`, `schedule`, `wiki` …
    /// `nil` when the server named none.
    public let activityType: String?

    /// When the activity happened, server time.
    public let mkdate: Date

    /// Stud.IP user id of the person who caused the activity; `nil` when
    /// the server named none. Lets the app skip people the user hid.
    public let actorId: String?

    /// Creates an activity from decoded values.
    public init(id: String, courseId: String?, activityType: String?, mkdate: Date, actorId: String? = nil) {
        self.id = id
        self.courseId = courseId
        self.activityType = activityType
        self.mkdate = mkdate
        self.actorId = actorId
    }
}
