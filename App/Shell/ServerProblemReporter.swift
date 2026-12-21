//
//  ServerProblemReporter.swift
//  App / Shell
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Shell-level state for the one notice a failed app call earns: a
//  server error, or a plugin answer that says the app sent something wrong.
//  The JSON:API client reports such a problem once the call has failed for
//  good; the shell shows it as a plain alert the person can hand to support
//  (``ServerProblemNotice``), with the HTTP status, the app-connect code if
//  there was one, and the log reference if the plugin set one. It never ends
//  the session – the request simply failed.
//

import Foundation
import Observation
import StudIpCore

@MainActor
@Observable
final class ServerProblemReporter {
    /// One shared sink: the client factory wires every client's problem hook
    /// here, and the shell observes it. A singleton (like the disclaimer
    /// store) so nothing has to be threaded through the dependency graph just
    /// to carry a transient notice.
    static let shared = ServerProblemReporter()

    /// How long a shown status and code stay quiet. A site in trouble fails
    /// every request; telling the person once is enough.
    static let quietPeriod: TimeInterval = 15 * 60

    /// What counts as the same problem. The reference differs per request.
    private struct Kind: Hashable {
        let status: Int
        let code: String?
    }

    /// The problem to show, or `nil`. Only one at a time: while a notice is up
    /// the next problems are dropped, so a burst of failing calls cannot
    /// stack a pile of alerts on the person.
    private(set) var current: JsonApiServerProblem?

    @ObservationIgnored private var lastShown: [Kind: Date] = [:]
    @ObservationIgnored private let sessionEpoch: SessionEpoch
    @ObservationIgnored private let now: () -> Date

    /// Tests pass their own session generation and clock.
    init(sessionEpoch: SessionEpoch = .shared, now: @escaping () -> Date = { Date() }) {
        self.sessionEpoch = sessionEpoch
        self.now = now
    }

    /// Records a problem for display, unless one is already showing, the same
    /// one was shown within the quiet period, or the session `epoch` the
    /// request belonged to has ended.
    func report(_ problem: JsonApiServerProblem, epoch: SessionEpoch.Token) {
        guard self.sessionEpoch.isCurrent(epoch), self.current == nil else { return }
        let kind = Kind(status: problem.status, code: problem.code)
        let now = self.now()
        // A clock set back must not silence the notice until it catches up.
        if let shown = self.lastShown[kind], (0 ..< Self.quietPeriod).contains(now.timeIntervalSince(shown)) { return }
        self.lastShown[kind] = now
        self.current = problem
    }

    /// Clears the shown notice.
    func dismiss() {
        self.current = nil
    }

    /// Forgets the notice and what was shown: the next account or site
    /// starts without them.
    func reset() {
        self.current = nil
        self.lastShown = [:]
    }

    /// The support-reportable message for a problem: an opening line, the
    /// details, and a line asking the person to report them.
    static func message(for problem: JsonApiServerProblem) -> String {
        [
            String(localized: "problem.alert.intro"),
            self.details(of: problem),
            String(localized: "problem.alert.report")
        ].joined(separator: "\n")
    }

    /// Status, app-connect code and log reference, one line each, the latter
    /// two when present – what the person copies or mails to support.
    static func details(of problem: JsonApiServerProblem) -> String {
        var lines = [String(localized: "problem.alert.status \(problem.status)")]
        if let code = problem.code, code.isEmpty == false {
            lines.append(String(localized: "problem.alert.code \(code)"))
        }
        if let reference = problem.reference, reference.isEmpty == false {
            lines.append(String(localized: "problem.alert.reference \(reference)"))
        }
        return lines.joined(separator: "\n")
    }

    /// The prefilled mail to the institution's support address; `nil` when
    /// the address does not form a URL. The app itself sends nothing.
    static func mailtoURL(to address: String, about problem: JsonApiServerProblem) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = address
        components.queryItems = [
            URLQueryItem(name: "subject", value: String(localized: "problem.mail.subject")),
            URLQueryItem(name: "body", value: String(localized: "problem.mail.body \(self.details(of: problem))"))
        ]
        return components.url
    }
}
