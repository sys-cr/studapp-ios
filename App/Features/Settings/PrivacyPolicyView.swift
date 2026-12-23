//
//  PrivacyPolicyView.swift
//  App / Features / Settings
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  In-app privacy summary.
//
//  The screen deliberately carries a short summary and a link, not the policy
//  itself: the binding text is a legal document that is reviewed and updated
//  on the web, and a second copy compiled into the app would silently go
//  stale. It also keeps the screen translatable – a full policy shipped in one
//  language reads as unfinished to everybody else.
//
//  Same five sections as the Android screen, so both platforms say the same
//  thing.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct PrivacyPolicyView: View {
    /// The institution's own privacy policy (app-connect `privacy_policy_url`).
    /// The institution is the controller, so its policy is the one that
    /// governs the data; without one the link is not shown.
    var institutionPrivacyURL: URL?

    /// One summary section. `id` exists only to key the `ForEach`.
    private struct Card: Identifiable {
        let id: String
        let title: LocalizedStringKey
        let body: LocalizedStringKey
    }

    private static let cards: [Card] = [
        Card(
            id: "responsible",
            title: "feat.settings.privacy.policy.responsible.title",
            body: "feat.settings.privacy.policy.responsible.body"
        ),
        Card(
            id: "notdoing",
            title: "feat.settings.privacy.policy.notdoing.title",
            body: "feat.settings.privacy.policy.notdoing.body"
        ),
        Card(
            id: "attestation",
            title: "feat.settings.privacy.policy.attestation.title",
            body: "feat.settings.privacy.policy.attestation.body"
        ),
        Card(
            id: "local",
            title: "feat.settings.privacy.policy.local.title",
            body: "feat.settings.privacy.policy.local.body"
        ),
        Card(
            id: "rights",
            title: "feat.settings.privacy.policy.rights.title",
            body: "feat.settings.privacy.policy.rights.body"
        ),
        Card(
            id: "canonical",
            title: "feat.settings.privacy.policy.canonical.title",
            body: "feat.settings.privacy.policy.canonical.body"
        )
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                ForEach(Self.cards) { card in
                    self.cardView(card)
                }
                if let institutionPrivacyURL {
                    self.linkRow(to: institutionPrivacyURL, label: "feat.settings.privacy.policy.institution_link")
                }
                self.canonicalLink
            }
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.l)
        }
        .background(StudAppColor.background.ignoresSafeArea())
        .studAppPushedNavBar(title: "feat.settings.privacy.policy.title", backTitle: "tab.settings.title")
    }

    private func cardView(_ card: Card) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(card.title)
                .font(StudAppFont.headline)
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)

            Text(card.body)
                .font(StudAppFont.body)
                .foregroundStyle(StudAppColor.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StudAppColor.brand.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
    }

    /// Opens the binding version. Same landing page the Android app links to.
    private var canonicalLink: some View {
        self.linkRow(
            to: .assert("https://studapp2.de/datenschutz.html"),
            label: "feat.settings.privacy.policy.open_full"
        )
    }

    private func linkRow(to url: URL, label: LocalizedStringKey) -> some View {
        Link(destination: url) {
            HStack(spacing: Spacing.s) {
                Image(systemName: "lock.shield")
                    .accessibilityHidden(true)
                Text(label)
                Spacer()
                Image(systemName: "arrow.up.right.square")
                    .studAppSymbolFont(size: 13, relativeTo: .footnote)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: HitTarget.minimum)
            .contentShape(Rectangle())
        }
    }
}

#if DEBUG
    #Preview("Privacy Policy") {
        NavigationStack {
            PrivacyPolicyView()
        }
    }
#endif
