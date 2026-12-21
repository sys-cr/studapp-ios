//
// BlubberPollPolicy.swift
// StudIpCore / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Stud.IP has no push. Blubber stays current by polling with intervals an
// institution may tune within hard bounds, backing off while a channel
// keeps failing. The capability gate decides whether Blubber exists for an
// institution at all.
//

import Foundation

/// Foreground polling intervals, validated against hard bounds.
public struct BlubberPollIntervals: Hashable, Sendable {
    /// Lowest interval an institution may configure.
    public static let minimum: TimeInterval = 5
    /// Highest interval an institution may configure.
    public static let maximum: TimeInterval = 600
    /// App defaults: 10 s while a channel is open, 30 s for the list, and
    /// backing off up to ``BlubberPollBackoff/maxDelay``.
    public static let defaults = BlubberPollIntervals(
        channelOpen: 10,
        list: 30,
        maxBackoff: BlubberPollBackoff.maxDelay
    )

    /// Seconds between deltas while a channel is open.
    public let channelOpen: TimeInterval
    /// Seconds between deltas while the conversation list is visible.
    public let list: TimeInterval
    /// Longest interval polls back off to while they keep failing.
    public let maxBackoff: TimeInterval

    private init(channelOpen: TimeInterval, list: TimeInterval, maxBackoff: TimeInterval) {
        self.channelOpen = channelOpen
        self.list = list
        self.maxBackoff = maxBackoff
    }

    /// Validates each value on its own; anything missing or outside the
    /// bounds falls back to the default for that value.
    public init(
        validatingChannelOpen channelOpen: TimeInterval?,
        list: TimeInterval?,
        maxBackoff: TimeInterval? = nil
    ) {
        self.init(
            channelOpen: Self.accepted(channelOpen) ?? Self.defaults.channelOpen,
            list: Self.accepted(list) ?? Self.defaults.list,
            maxBackoff: Self.accepted(maxBackoff) ?? Self.defaults.maxBackoff
        )
    }

    /// Intervals for an institution, from its directory record.
    public init(for organization: Organization) {
        self.init(
            validatingChannelOpen: organization.pollIntervals?.blubberChannelSeconds.map(TimeInterval.init),
            list: organization.pollIntervals?.blubberListSeconds.map(TimeInterval.init),
            maxBackoff: organization.pollIntervals?.blubberMaxBackoffSeconds.map(TimeInterval.init)
        )
    }

    private static func accepted(_ value: TimeInterval?) -> TimeInterval? {
        guard let value, value >= self.minimum, value <= self.maximum else { return nil }
        return value
    }
}

/// Backoff for a channel or list whose polls keep failing.
public enum BlubberPollBackoff {
    /// Upper bound of the backed-off interval unless the institution sets
    /// its own (``BlubberPollIntervals/maxBackoff``).
    public static let maxDelay: TimeInterval = 600

    /// `base · 2^failures`, capped at `maxDelay`, spread by ±20 %; `jitter`
    /// is a uniform random value in `0...1`. A cap below `base` never makes
    /// polling faster than `base`.
    public static func delay(
        base: TimeInterval,
        consecutiveFailures: Int,
        jitter: Double,
        maxDelay: TimeInterval = BlubberPollBackoff.maxDelay
    ) -> TimeInterval {
        let cap = max(maxDelay, base)
        let raw = min(cap, base * pow(2, Double(max(0, consecutiveFailures))))
        let clamped = min(max(jitter, 0), 1)
        return raw * (0.8 + 0.4 * clamped)
    }
}

/// Whether Blubber exists for an institution.
public enum BlubberCapability {
    /// Feature key in the institution's directory record.
    public static let featureKey = "blubber"

    /// `true` when the directory lists Blubber for the institution.
    public static func isEnabled(for organization: Organization) -> Bool {
        organization.hasFeature(self.featureKey)
    }
}
