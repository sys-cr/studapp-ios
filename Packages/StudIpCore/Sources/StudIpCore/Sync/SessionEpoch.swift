//
//  SessionEpoch.swift
//  StudIpCore / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Process-wide session generation. The logout advances it before anything
//  else; long-running work captures the value when it starts and checks it
//  right before it persists or publishes. A sync that was in the air while
//  the user signed out therefore drops its result instead of writing the
//  previous account's rows, widget events or Spotlight items back after the
//  wipe – where the next account of the same organisation would see them.
//

import Foundation

/// Monotonic generation counter of the signed-in session.
///
/// `@unchecked Sendable`: the only mutable state is `value`, guarded by
/// `lock`. A lock rather than an actor, because the check has to be
/// synchronous right before a write – an `await` in between would reopen
/// the window it closes.
public final class SessionEpoch: @unchecked Sendable {
    /// One captured generation.
    public struct Token: Sendable, Equatable {
        fileprivate let value: UInt64
    }

    /// The instance the app and its sync services share.
    public static let shared = SessionEpoch()

    private let lock = NSLock()
    private var value: UInt64 = 0

    /// Creates an independent counter; tests use their own.
    public init() {}

    /// The generation of the session that is active now.
    public var current: Token {
        self.lock.lock()
        defer { self.lock.unlock() }
        return Token(value: self.value)
    }

    /// Ends the current generation. Every token captured before is stale
    /// from here on.
    @discardableResult
    public func advance() -> Token {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.value &+= 1
        return Token(value: self.value)
    }

    /// `true` while no logout happened since `token` was captured.
    public func isCurrent(_ token: Token) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        return token.value == self.value
    }

    /// Throws `CancellationError` once `token` is stale, so a sync path
    /// unwinds through its existing cancellation handling.
    public func check(_ token: Token) throws {
        if self.isCurrent(token) == false { throw CancellationError() }
    }
}
