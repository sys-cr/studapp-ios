//
//  HiddenAuthorsView.swift
//  App / Features / Settings
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Undo for "Hide person": the settings row appears once someone is
//  hidden and leads to the list, where each person can be shown again.
//

import StudIpUI
import SwiftUI

/// Settings row; renders nothing while nobody is hidden.
struct HiddenAuthorsRow: View {
    let orgId: String

    @State private var authors: [HiddenAuthor] = []

    var body: some View {
        Group {
            if self.authors.isEmpty == false {
                StudAppSettingsDivider()
                NavigationLink {
                    HiddenAuthorsView(orgId: self.orgId)
                } label: {
                    StudAppSettingsLinkLabel(
                        "feat.settings.hidden_authors.title",
                        summary: Text(verbatim: "\(self.authors.count)"),
                        symbol: .systemImage("eye.slash")
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .onAppear { self.reload() }
        .onReceive(NotificationCenter.default.publisher(for: HiddenAuthorsStore.didChangeNotification)) { _ in
            self.reload()
        }
    }

    private func reload() {
        self.authors = HiddenAuthorsStore.all(forOrgId: self.orgId)
    }
}

/// Everyone hidden in the current org, each with "Show again".
struct HiddenAuthorsView: View {
    let orgId: String

    @State private var authors: [HiddenAuthor] = []

    var body: some View {
        List {
            Section {
                ForEach(self.authors) { author in
                    HStack(spacing: Spacing.m) {
                        VStack(alignment: .leading, spacing: Spacing.xxs) {
                            if let name = author.name, name.isEmpty == false {
                                Text(verbatim: name)
                            } else {
                                Text("feat.settings.hidden_authors.unnamed")
                            }
                            Text("feat.settings.hidden_authors.since \(Self.dateText(author.hiddenAt))")
                                .font(StudAppFont.caption)
                                .foregroundStyle(StudAppColor.textSecondary)
                        }
                        Spacer(minLength: Spacing.s)
                        Button("feat.settings.hidden_authors.unhide") {
                            HiddenAuthorsStore.unhide(id: author.id, orgId: self.orgId)
                            self.reload()
                        }
                        .buttonStyle(.bordered)
                        .frame(minHeight: HitTarget.minimum)
                    }
                    .accessibilityElement(children: .combine)
                }
            } footer: {
                Text("feat.settings.hidden_authors.footer")
            }
        }
        .overlay {
            if self.authors.isEmpty {
                StudAppEmptyState(
                    systemImage: "eye",
                    title: "feat.settings.hidden_authors.empty.title",
                    description: "feat.settings.hidden_authors.empty.description"
                )
            }
        }
        .studAppPushedNavBar(title: "feat.settings.hidden_authors.title", backTitle: "tab.settings.title")
        .onAppear { self.reload() }
    }

    private func reload() {
        self.authors = HiddenAuthorsStore.all(forOrgId: self.orgId)
    }

    private static func dateText(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }
}
