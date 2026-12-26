//
//  JsonApiClient+SendOnce.swift
//  StudIpCore / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Stud.IP has no idempotency key for messages and announcements. When the
//  answer to a send gets lost, the message may have gone out nevertheless;
//  sending it again would reach everybody twice. A send without an answer is
//  therefore looked up in Stud.IP, right away and before the next attempt.
//

import Foundation

/// A resource a person sends and Stud.IP lists afterwards.
public protocol SentResource: JsonApiResource {
    /// Subject or title, as it was sent.
    var sentTitle: String { get }
}

extension MessageResource: SentResource {
    public var sentTitle: String {
        self.subject
    }
}

extension AnnouncementResource: SentResource {
    public var sentTitle: String {
        self.topic
    }
}

/// What a person wrote, to tell a repeated send from a changed one.
public struct OutgoingText: Sendable, Equatable {
    /// Subject or title.
    public let title: String
    /// Body text.
    public let body: String
    /// The people it goes to, where the person picked them.
    public let recipientIds: Set<String>

    /// Creates the comparable content of a send.
    public init(title: String, body: String, recipientIds: Set<String> = []) {
        self.title = title
        self.body = body
        self.recipientIds = recipientIds
    }
}

/// A send whose answer was lost.
public struct UnansweredSend: Sendable, Equatable {
    /// What was sent.
    public let text: OutgoingText
    /// What Stud.IP listed before the attempt; `nil` when that is unknown.
    let knownIds: Set<String>?

    enum Outcome: Equatable {
        case arrived(id: String)
        case missing
        case unknown
    }

    /// Looks for this send among the newest entries Stud.IP lists.
    func outcome(in newest: [some SentResource]?) -> Outcome {
        guard let newest else { return .unknown }
        let title = Self.comparable(self.text.title)
        let candidates = newest.filter { Self.comparable($0.sentTitle) == title }
        guard let knownIds else { return candidates.isEmpty ? .missing : .unknown }
        return candidates.first { knownIds.contains($0.id) == false }.map { .arrived(id: $0.id) } ?? .missing
    }

    private static func comparable(_ title: String) -> String {
        title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// Why nobody knows yet whether a send reached Stud.IP, or why it was held back.
public enum SendOnceError: Error, Equatable, Sendable {
    /// No answer, and Stud.IP does not list it (yet) or could not be asked.
    /// Hand the attempt to the next try.
    case unconfirmed(UnansweredSend)
    /// The earlier attempt did arrive. The text was changed since; the new
    /// one was not sent.
    case earlierArrived
}

public extension JsonApiClient {
    /// Sends `body` unless `earlier`, an attempt without an answer, reached
    /// Stud.IP after all. Returns the ID of what Stud.IP stored.
    ///
    /// - Parameters:
    ///   - resource: What is sent.
    ///   - body: The write body.
    ///   - path: Where it is posted to.
    ///   - text: The same content, comparable with an earlier attempt.
    ///   - earlier: The attempt the last call reported as unconfirmed.
    ///   - newest: Loads the newest entries of the list it appears in.
    func postOnce<R: SentResource>(
        _ resource: R.Type,
        body: JsonApiWriteBody,
        at path: String,
        text: OutgoingText,
        earlier: UnansweredSend?,
        newest: @Sendable () async throws -> [R]
    ) async throws -> String? {
        let listed: [R]?
        do {
            listed = try await Self.listedEntries(newest)
        } catch {
            guard let earlier else { throw error }
            throw SendOnceError.unconfirmed(earlier)
        }
        if let earlier, let id = try Self.settle(earlier, text: text, listed: listed) { return id }
        let attempt = UnansweredSend(text: text, knownIds: listed.map { Set($0.map(\.id)) })
        do {
            return try await self.post(resource, body: body, at: path).data.items.first?.id
        } catch where Self.leavesOutcomeOpen(error) {
            guard case let .arrived(id) = await attempt.outcome(in: try? newest()) else {
                throw SendOnceError.unconfirmed(attempt)
            }
            return id
        }
    }

    /// The newest messages the signed-in person sent.
    func newestSentMessages() async throws -> [MessageResource] {
        let userId = try await self.currentUserId()
        return try await self.fetch(MessageResource.self, at: "users/\(userId)/outbox", pageSize: self.pageSize())
            .data.items
    }

    /// The listed entries, `nil` when the server does not hand them out.
    /// Without a connection the send would fail as well, so that error stands.
    private static func listedEntries<R>(_ newest: () async throws -> [R]) async throws -> [R]? {
        do {
            return try await newest()
        } catch let error as JsonApiError where error.isConnectionFailure == false {
            return nil
        }
    }

    /// The ID `earlier` has in Stud.IP, or `nil` when it did not arrive.
    private static func settle(
        _ earlier: UnansweredSend,
        text: OutgoingText,
        listed: [some SentResource]?
    ) throws -> String? {
        switch earlier.outcome(in: listed) {
        case let .arrived(id):
            guard earlier.text == text else { throw SendOnceError.earlierArrived }
            return id
        case .unknown:
            throw SendOnceError.unconfirmed(earlier)
        case .missing:
            return nil
        }
    }

    /// Whether the server may have carried out a request that failed with `error`.
    private static func leavesOutcomeOpen(_ error: any Error) -> Bool {
        if let error = error as? JsonApiError { return error.provesNothingHappened == false }
        return error is CancellationError
    }
}
