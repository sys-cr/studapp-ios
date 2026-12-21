//
//  ActivityNotificationPoller.swift
//  StudIpPlatform / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The notification half of a background refresh: read the activity stream
//  for what happened since the previous look, and announce it in one
//  summary notification.
//
//  The baseline is per organisation and only ever moves forward after a
//  read that succeeded, so:
//    - the very first run only records "now" – a fresh install or a new
//      sign-in never announces the backlog;
//    - a failed read (offline, server without the route, refusal) keeps
//      the baseline, and the next run covers the gap;
//    - with notifications switched off or not permitted nothing is read,
//      and the baseline moves on, so switching them on later does not
//      announce everything that happened in between;
//    - a sign-out during the run writes nothing and posts nothing; the
//      teardown has removed the baseline already.
//

import Foundation
import OSLog
import StudIpCore

/// Reads the activity delta for one organisation and posts the summary.
public final class ActivityNotificationPoller: Sendable {
    /// What one poll did – logged, and asserted on in tests.
    public enum Outcome: Equatable, Sendable, CustomStringConvertible {
        /// First run for the organisation: the baseline was set, nothing read.
        case baselineSet
        /// Notifications are off or not permitted: the baseline moved, nothing read.
        case muted
        /// The stream could not be read; the baseline stays.
        case unavailable
        /// The stream was read and had nothing new.
        case nothingNew
        /// The stream had this many new activities; one notification was attempted.
        case announced(Int)
        /// The account was signed out during the poll; nothing written.
        case signedOut

        /// Log form; carries counts only.
        public var description: String {
            switch self {
            case .baselineSet: "baselineSet"
            case .muted: "muted"
            case .unavailable: "unavailable"
            case .nothingNew: "nothingNew"
            case let .announced(count): "announced(\(count))"
            case .signedOut: "signedOut"
            }
        }
    }

    /// Reads the activities of `[start, end]` for an organisation; `nil`
    /// when the stream could not be read.
    public typealias Fetch = @Sendable (_ orgId: String, _ start: Date, _ end: Date) async -> [Activity]?

    /// Furthest a poll looks back. Background refresh can pause for weeks
    /// while the app goes unused; a notification about a month of activity
    /// would be noise, not news.
    static let maxLookBack: TimeInterval = 7 * 24 * 60 * 60

    private let fetch: Fetch
    private let dispatcher: NotificationDispatcher
    private let settings: BackgroundSyncSettings
    private let sessionEpoch: SessionEpoch
    private let now: @Sendable () -> Date

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "platform.sync.activity"
    )

    /// Creates the poller over a stream reader and the notification dispatcher.
    public init(
        fetch: @escaping Fetch,
        dispatcher: NotificationDispatcher,
        settings: BackgroundSyncSettings,
        sessionEpoch: SessionEpoch = .shared,
        now: @Sendable @escaping () -> Date = { Date() }
    ) {
        self.fetch = fetch
        self.dispatcher = dispatcher
        self.settings = settings
        self.sessionEpoch = sessionEpoch
        self.now = now
    }

    /// Polls once for `orgId` on behalf of the session `epoch` belongs to.
    @discardableResult
    public func poll(orgId: String, epoch: SessionEpoch.Token) async -> Outcome {
        let now = self.now()
        // A baseline in the future means the clock was set back; starting
        // over is the only window that cannot announce something twice.
        guard let last = self.settings.lastActivityPoll(forOrgId: orgId), last <= now else {
            return self.advance(to: now, orgId: orgId, epoch: epoch, outcome: .baselineSet)
        }
        guard self.settings.areNotificationsEnabled, await self.dispatcher.isAuthorized() else {
            return self.advance(to: now, orgId: orgId, epoch: epoch, outcome: .muted)
        }

        // Both ends of the server's window are inclusive and in whole
        // seconds; the second after the previous end is the first not yet seen.
        let start = max(last.addingTimeInterval(1), now.addingTimeInterval(-Self.maxLookBack))
        guard let activities = await self.fetch(orgId, start, now) else {
            Self.logger.info("Activity poll – stream unavailable, baseline kept.")
            return self.sessionEpoch.isCurrent(epoch) ? .unavailable : .signedOut
        }
        guard self.sessionEpoch.isCurrent(epoch) else { return .signedOut }
        guard activities.isEmpty == false else {
            return self.advance(to: now, orgId: orgId, epoch: epoch, outcome: .nothingNew)
        }

        let sessionEpoch = self.sessionEpoch
        await self.dispatcher.notifyAboutActivities(activities, orgId: orgId) {
            sessionEpoch.isCurrent(epoch)
        }
        return self.advance(to: now, orgId: orgId, epoch: epoch, outcome: .announced(activities.count))
    }

    /// Moves the baseline to `date` while the session is still the one the
    /// poll started for.
    private func advance(to date: Date, orgId: String, epoch: SessionEpoch.Token, outcome: Outcome) -> Outcome {
        guard self.sessionEpoch.isCurrent(epoch) else { return .signedOut }
        self.settings.setLastActivityPoll(date, forOrgId: orgId)
        return outcome
    }
}
