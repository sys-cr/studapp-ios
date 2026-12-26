//
//  FullSyncPolicy.swift
//  StudIpCore / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A delta fetch (`filter[updated_since]`) only returns changed rows, so it
//  can never tell the app that something was deleted on the server. At
//  least once a day an aggregated sync therefore fetches everything and,
//  if every branch succeeded, removes cached rows the server no longer
//  returns. A partial result never deletes anything.
//

import Foundation

/// Delta-vs-full decision and stamp bookkeeping for aggregated syncs.
public enum FullSyncPolicy {
    /// Maximum age of the last full fetch before the next run fetches
    /// everything again. Cheap resources keep the daily rhythm.
    public static let fullFetchInterval: TimeInterval = 24 * 60 * 60

    /// The mailbox pages a full fetch over every message – on a real account
    /// nine hundred of them, and the round trips are serial because each
    /// page's link comes from the one before. Detecting a mail deleted on the
    /// server is not worth a minute of traffic every day, so the mailbox runs
    /// the full fetch weekly.
    public static let mailboxFullFetchInterval: TimeInterval = 7 * 24 * 60 * 60

    /// How far a delta fetch reaches back before the last successful run.
    /// The stamp comes from the device clock, while the server compares it
    /// with its own `chdate`: a device clock running ahead of the server
    /// would otherwise skip every change made in that gap until the next full
    /// fetch. Rows inside the margin are fetched twice; the upsert makes that
    /// harmless.
    public static let deltaOverlap: TimeInterval = 15 * 60

    /// The `updated_since` stamp for a delta fetch – the last successful
    /// run minus ``deltaOverlap`` – or `nil` when a full fetch is due: no
    /// prior run, no full fetch within ``fullFetchInterval``, a clock that
    /// went backwards, a server that rejects the filter, or a forced refresh.
    public static func deltaStamp(
        prior: SyncOperation?,
        now: Date,
        deltaRejected: Bool = false,
        force: Bool = false,
        interval: TimeInterval = Self.fullFetchInterval
    ) -> Date? {
        guard force == false, deltaRejected == false,
              let lastSuccess = prior?.lastSuccessAt,
              let lastFull = prior?.lastFullSyncAt
        else { return nil }
        let clockWentBack = now < lastSuccess
        let fullFetchDue = now.timeIntervalSince(lastFull) >= interval
        return clockWentBack || fullFetchDue ? nil : lastSuccess.addingTimeInterval(-Self.deltaOverlap)
    }

    /// Whether the next run has to page everything: without a completed
    /// full fetch inside ``fullFetchInterval`` a shortcut would keep rows
    /// the server has since deleted.
    public static func fullFetchDue(
        prior: SyncOperation?,
        now: Date,
        interval: TimeInterval = Self.fullFetchInterval
    ) -> Bool {
        guard let lastFull = prior?.lastFullSyncAt else { return true }
        return now.timeIntervalSince(lastFull) >= interval
    }

    /// Whether a run at `lastSuccess` is recent enough to skip the next one.
    /// A clock set back since then ends the cooldown: nobody knows how long
    /// ago the run was.
    public static func isCoolingDown(since lastSuccess: Date?, now: Date, seconds: TimeInterval) -> Bool {
        guard let lastSuccess else { return false }
        let elapsed = now.timeIntervalSince(lastSuccess)
        return elapsed >= 0 && elapsed < seconds
    }

    /// Whether a finished run may delete rows missing from its result.
    public static func mayReconcile(wasFullFetch: Bool, anyBranchFailed: Bool) -> Bool {
        wasFullFetch && anyBranchFailed == false
    }

    /// The record to store after a run in which every branch succeeded.
    /// `startedAt` is captured before the fetch, so changes made while it
    /// ran are picked up next time.
    public static func completedOperation(
        prior: SyncOperation?,
        orgId: String,
        resource: SyncResource,
        startedAt: Date,
        wasFullFetch: Bool
    ) -> SyncOperation {
        SyncOperation(
            orgId: orgId,
            resource: resource,
            lastSuccessAt: startedAt,
            lastAttemptAt: startedAt,
            filterUpdatedSince: startedAt,
            status: .idle,
            failureReason: nil,
            failureCount: prior?.failureCount ?? 0,
            lastFullSyncAt: wasFullFetch ? startedAt : prior?.lastFullSyncAt
        )
    }
}
