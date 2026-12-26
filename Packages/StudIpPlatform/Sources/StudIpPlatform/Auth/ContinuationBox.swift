//
//  ContinuationBox.swift
//  StudIpPlatform / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import Foundation
import StudIpCore

/// Lock-protected box around an awaiting OAuth continuation.
///
/// Both the AppAuth callback and Task-cancellation can resume the
/// awaiting continuation. `withCheckedThrowingContinuation`
/// traps on double-resume; this box keeps the second attempt away from
/// it so the cancellation race never crashes the process. Tokens that
/// arrive after the end are valid all the same and go to `discard`.
/// `@unchecked Sendable`: the continuation is only touched under `lock`.
final class ContinuationBox: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<OAuth2Tokens, Error>?
    private var finished = false
    /// The result of a flow that ended before its continuation was
    /// attached: a task cancelled before it started.
    private var earlyResult: Result<OAuth2Tokens, Error>?
    private let discard: DiscardTokens

    init(discard: @escaping DiscardTokens) {
        self.discard = discard
    }

    func attach(_ continuation: CheckedContinuation<OAuth2Tokens, Error>) {
        self.lock.lock()
        let result = self.earlyResult
        self.earlyResult = nil
        if result == nil { self.continuation = continuation }
        self.lock.unlock()
        if let result { continuation.resume(with: result) }
    }

    /// `true` once the flow was resumed – by a result or by the caller's
    /// cancellation. The presenter checks it before opening the sheet:
    /// a cancel that arrived before the main-actor hop must not be
    /// followed by a browser sheet nobody waits for.
    var isFinished: Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.finished
    }

    func resume(throwing error: Error) {
        self.resume(with: .failure(error))
    }

    func resume(returning value: OAuth2Tokens) {
        self.resume(with: .success(value))
    }

    private func resume(with result: Result<OAuth2Tokens, Error>) {
        self.lock.lock()
        let isLate = self.finished
        let cont = self.continuation
        self.continuation = nil
        if cont == nil, isLate == false { self.earlyResult = result }
        self.finished = true
        self.lock.unlock()
        cont?.resume(with: result)
        if isLate, case let .success(tokens) = result { self.discard(tokens) }
    }
}
