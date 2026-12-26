//
//  ComposerNotice.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import Foundation

/// What the composers for messages and announcements say about a send whose
/// answer was lost. Neither case is a plain failure: something may have
/// arrived, or has.
enum ComposerNotice: CaseIterable {
    /// Nobody knows yet whether it arrived.
    case unconfirmed
    /// The earlier version arrived, the changed one was not sent.
    case earlierArrived

    init?(messageKey: String) {
        guard let notice = Self.allCases.first(where: { $0.messageKey == messageKey }) else { return nil }
        self = notice
    }

    var titleKey: LocalizedStringResource {
        switch self {
        case .unconfirmed: "feat.composer.error.unconfirmed.title"
        case .earlierArrived: "feat.composer.notice.earlier_arrived.title"
        }
    }

    var messageKey: String {
        switch self {
        case .unconfirmed: "feat.composer.error.unconfirmed"
        case .earlierArrived: "feat.composer.notice.earlier_arrived"
        }
    }
}
