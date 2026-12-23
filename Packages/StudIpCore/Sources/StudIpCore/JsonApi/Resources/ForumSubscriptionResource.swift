//
//  ForumSubscriptionResource.swift
//  StudIpCore
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  What a person subscribed to in a course's forum: a discussion or a topic.
//

import Foundation

/// Incoming JSON:API resource for a forum subscription (`type = "forum-subscriptions"`).
public struct ForumSubscriptionResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "forum-subscriptions"

    /// Subscription ID.
    public let id: String
    /// The discussion or topic. Only sent when asked for with `include=subject`.
    public let subjectId: String?
    /// `all`, `replies_only` or `none`.
    public let notificationType: String?

    /// Whether the subscription notifies at all.
    public var isActive: Bool {
        self.notificationType != "none"
    }

    enum CodingKeys: String, CodingKey {
        case id
        case subjectId = "subject-id"
        case notificationType = "notification-type"
    }
}
