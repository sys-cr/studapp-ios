//
// BlubberChannelRow.swift
// StudIpUI / Components / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// One conversation as its own card. The kind of channel (private chat,
// course, institute, public stream) is carried three ways – icon, tint
// and a spelled-out tag – so it never depends on colour alone.
//

import SwiftUI

/// Kind of Blubber channel as shown in the list.
public enum BlubberChannelKind: Hashable, Sendable, CaseIterable {
    case privateChat
    case course
    case institute
    case stream

    /// SF Symbol for the leading tile and the tag.
    public var systemImage: String {
        switch self {
        case .privateChat: "person.2.fill"
        case .course: "graduationcap.fill"
        case .institute: "building.2.fill"
        case .stream: "globe"
        }
    }

    /// Tint used for the tile and the tag; always paired with icon + text.
    public var tint: Color {
        switch self {
        case .privateChat: StudAppColor.accent
        case .course: StudAppColor.info
        case .institute: StudAppColor.warning
        case .stream: StudAppColor.success
        }
    }
}

/// Conversation list row, rendered as a card.
public struct BlubberChannelRow: View {
    private let name: String
    private let kind: BlubberChannelKind
    private let kindLabel: String
    private let detailText: String?
    private let previewText: String?
    private let lastActivity: Date?
    private let unreadCount: Int
    private let unreadA11yText: String
    private let tintOverride: Color?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Creates a row; `kindLabel` is the localised name of the kind,
    /// `detailText` an optional second line such as the member count,
    /// `tint` replaces the kind colour (a course keeps its own colour).
    public init(
        name: String,
        kind: BlubberChannelKind,
        kindLabel: String,
        detailText: String? = nil,
        previewText: String?,
        lastActivity: Date?,
        unreadCount: Int,
        unreadA11yText: String,
        tint: Color? = nil
    ) {
        self.name = name
        self.kind = kind
        self.kindLabel = kindLabel
        self.detailText = detailText
        self.previewText = previewText
        self.lastActivity = lastActivity
        self.unreadCount = unreadCount
        self.unreadA11yText = unreadA11yText
        self.tintOverride = tint
    }

    private var tint: Color {
        self.tintOverride ?? self.kind.tint
    }

    /// The rendered view.
    public var body: some View {
        Group {
            if self.dynamicTypeSize.isAccessibilitySize { self.stackedContent } else { self.rowContent }
        }
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, minHeight: HitTarget.minimum, alignment: .leading)
        .background(StudAppColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: Radius.card))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: Radius.card)
                .fill(self.tint)
                .frame(width: 4)
                .padding(.vertical, Spacing.s)
                .padding(.leading, Spacing.xxs)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(self.unreadCount > 0 ? self.unreadA11yText : "")
        .accessibilityAddTraits(.isButton)
    }

    /// Default layout: tile left, text column, badge right.
    private var rowContent: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            self.tile
            VStack(alignment: .leading, spacing: Spacing.xs) {
                HStack(alignment: .firstTextBaseline) {
                    self.title
                    Spacer(minLength: Spacing.s)
                    self.activity
                }
                HStack(spacing: Spacing.s) {
                    self.kindTag
                    self.detail
                }
                self.preview
            }
            if self.unreadCount > 0 { self.badge }
        }
    }

    /// Accessibility text sizes: everything in one column, nothing truncates.
    private var stackedContent: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: Spacing.s) {
                self.kindTag
                Spacer(minLength: 0)
                if self.unreadCount > 0 { self.badge }
            }
            self.title
            self.detail
            self.preview
            self.activity
        }
    }

    private var title: some View {
        Text(self.name)
            .font(StudAppFont.headline.weight(self.unreadCount > 0 ? .bold : .semibold))
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var activity: some View {
        if let lastActivity {
            StudAppRelativeTimestamp(date: lastActivity, action: .received)
                .font(StudAppFont.caption)
                .foregroundStyle(StudAppColor.textSecondary)
        }
    }

    @ViewBuilder private var detail: some View {
        if let detailText {
            Text(detailText).font(StudAppFont.caption).foregroundStyle(StudAppColor.textSecondary)
        }
    }

    @ViewBuilder private var preview: some View {
        if let previewText {
            Text(previewText)
                .font(StudAppFont.subheadline)
                .foregroundStyle(self.unreadCount > 0 ? Color.primary : StudAppColor.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var tile: some View {
        Image(systemName: self.kind.systemImage)
            .studAppSymbolFont(size: 18, weight: .semibold, relativeTo: .headline)
            .foregroundStyle(self.tint)
            .frame(width: 36, height: 36)
            .background(self.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: Radius.button))
            .accessibilityHidden(true)
    }

    /// Icon and capsule carry the tint, the wording stays in the text
    /// colour: tinted lettering on a 14 % tint of the same colour lands
    /// between 3.2:1 and 4.0:1 for two of the four kinds.
    private var kindTag: some View {
        HStack(spacing: Spacing.xxs) {
            Image(systemName: self.kind.systemImage)
                .imageScale(.small)
                .foregroundStyle(self.tint)
                .accessibilityHidden(true)
            Text(self.kindLabel)
                .foregroundStyle(Color.primary)
        }
        .font(StudAppFont.caption2.weight(.semibold))
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, Spacing.xxs)
        .background(self.tint.opacity(0.14), in: Capsule())
    }

    private var badge: some View {
        Text(String(self.unreadCount))
            .font(StudAppFont.caption.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, Spacing.s)
            .padding(.vertical, Spacing.xxs)
            .background(StudAppColor.accent, in: Capsule())
            .accessibilityHidden(true)
    }
}

/// Section header of the conversation list, one per kind.
public struct BlubberChannelSectionHeader: View {
    private let kind: BlubberChannelKind
    private let title: String
    private let note: String?

    /// Creates the header with the localised section title; `note` adds a
    /// second line, used to spell out who can read the channels below.
    public init(kind: BlubberChannelKind, title: String, note: String? = nil) {
        self.kind = kind
        self.title = title
        self.note = note
    }

    /// The rendered view.
    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            // The tint carries the kind on the icon and on the card edge;
            // the label itself stays in the text colour, because a tinted
            // label of this size misses the contrast minimum on several
            // of the four tints.
            HStack(spacing: Spacing.xs) {
                Image(systemName: self.kind.systemImage)
                    .imageScale(.small)
                    .foregroundStyle(self.kind.tint)
                    .accessibilityHidden(true)
                Text(self.title)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
            .font(StudAppFont.footnote.weight(.semibold))
            if let note = self.note {
                Text(note)
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Spacing.l)
        .padding(.bottom, Spacing.xs)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
