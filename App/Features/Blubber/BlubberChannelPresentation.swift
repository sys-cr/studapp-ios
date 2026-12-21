//
// BlubberChannelPresentation.swift
// App / Features / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Localised presentation of a channel's kind and counts.
//

import Foundation
import StudIpCore
import StudIpUI

extension BlubberContextType {
    /// UI kind for the list card.
    var kind: BlubberChannelKind {
        switch self {
        case .private: .privateChat
        case .course: .course
        case .institute: .institute
        case .public: .stream
        }
    }

    /// Short tag text ("Privat", "Veranstaltung", …).
    var kindLabel: String {
        switch self {
        case .private: String(localized: "feat.blubber.kind.private")
        case .course: String(localized: "feat.blubber.kind.course")
        case .institute: String(localized: "feat.blubber.kind.institute")
        case .public: String(localized: "feat.blubber.kind.public")
        }
    }

    /// Section title of the conversation list.
    var sectionTitle: String {
        switch self {
        case .private: String(localized: "feat.blubber.section.private")
        case .course: String(localized: "feat.blubber.section.course")
        case .institute: String(localized: "feat.blubber.section.institute")
        case .public: String(localized: "feat.blubber.section.public")
        }
    }

    /// Second header line: who can read the channels of this section.
    var sectionNote: String? {
        switch self {
        case .public: String(localized: "feat.blubber.section.public.note")
        case .private, .course, .institute: nil
        }
    }

    /// Order of the sections in the list.
    static let listOrder: [BlubberContextType] = [.public, .private, .course, .institute]
}

enum BlubberPresentation {
    /// "N ungelesene Nachrichten" for VoiceOver.
    static func unreadText(_ count: Int) -> String {
        String(localized: "feat.blubber.unread.a11y \(count)")
    }

    /// "N neue Nachrichten" for the divider.
    static func dividerText(_ count: Int) -> String {
        String(localized: "feat.blubber.channel.unread_divider \(count)")
    }

    /// "14. Mai bis 2. Juni" for a gap row.
    static func periodText(_ range: BlubberRange) -> String {
        let formatter = DateIntervalFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: range.from, to: range.to)
    }
}
