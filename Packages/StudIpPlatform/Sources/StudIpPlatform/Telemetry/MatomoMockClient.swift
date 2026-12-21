//
//  MatomoMockClient.swift
//  StudIpPlatform / Telemetry
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Mock implementation of ``MatomoClient`` without an HTTP backend.
//  Feeds events into a ring buffer (cap 200) that tests + debug builds
//  can inspect, and writes them additionally to the structured log
//  (`category: telemetry.matomo`).
//
//  This is the client the app wires: nothing leaves the device. The
//  event stream can be inspected via Console.app / the Xcode console.
//

import Foundation
import OSLog
import StudIpCore

/// MatomoClient that keeps events in an in-memory ring buffer and the log instead of sending them.
public actor MatomoMockClient: MatomoClient {
    /// Size of the ring buffer. Oldest events fall out when the buffer
    /// is full – there is no persistence.
    public static let bufferCapacity: Int = 200

    /// One event captured by the mock client.
    public struct LoggedEvent: Hashable, Sendable {
        /// Time the event was captured.
        public let timestamp: Date
        /// Matomo event category.
        public let category: String
        /// Matomo event action.
        public let action: String
        /// Optional Matomo event name.
        public let name: String?
        /// Custom dimensions active when the event was captured.
        public let dimensions: MatomoDimensions?
    }

    private var enabled: Bool
    private var dimensions: MatomoDimensions?
    private var buffer: [LoggedEvent] = []

    private let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "telemetry.matomo"
    )

    /// Creates a mock client with the given initial opt-in state.
    public init(enabled: Bool = false) {
        self.enabled = enabled
    }

    /// Turns tracking on or off and logs the change.
    public func setEnabled(_ enabled: Bool) async {
        guard self.enabled != enabled else { return }
        self.enabled = enabled
        self.logger.info("Matomo opt-in: \(enabled, privacy: .public)")
    }

    /// Sets the custom dimensions attached to subsequent events.
    public func setDimensions(_ dimensions: MatomoDimensions) async {
        self.dimensions = dimensions
        // `orgId` is an opaque UUID / slug without personal reference
        // – may be logged with `privacy: .public`.
        self.logger.debug(
            "dimensions: orgId=\(dimensions.orgId ?? "<none>", privacy: .public), version=\(dimensions.appVersion, privacy: .public)"
        )
    }

    /// Buffers and logs the event when tracking is enabled.
    public func track(_ event: MatomoEvent) async {
        guard self.enabled else { return }
        let wire = event.wire
        let logged = LoggedEvent(
            timestamp: Date(),
            category: wire.category,
            action: wire.action,
            name: wire.name,
            dimensions: self.dimensions
        )
        self.appendToBuffer(logged)

        // `category`/`action`/`name` come from a ``MatomoEvent``
        // allow-list – never free user input. Therefore
        // `privacy: .public` is OK.
        if let name = wire.name {
            self.logger.debug(
                "track \(wire.category, privacy: .public)/\(wire.action, privacy: .public): \(name, privacy: .public)"
            )
        } else {
            self.logger.debug(
                "track \(wire.category, privacy: .public)/\(wire.action, privacy: .public)"
            )
        }
    }

    /// Snapshot of the most recently buffered events (FIFO). Tests +
    /// debug tools can use this to verify tracking plausibility.
    public func recentEvents() async -> [LoggedEvent] {
        self.buffer
    }

    /// Clears the event buffer.
    public func reset() async {
        self.buffer.removeAll()
    }

    // MARK: - Private

    private func appendToBuffer(_ event: LoggedEvent) {
        if self.buffer.count >= Self.bufferCapacity {
            self.buffer.removeFirst(self.buffer.count - Self.bufferCapacity + 1)
        }
        self.buffer.append(event)
    }
}
