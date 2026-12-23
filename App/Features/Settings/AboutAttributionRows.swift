//
//  AboutAttributionRows.swift
//  App / Features / Settings
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The app's Appropriate Legal Notices (GPL-3.0) in Settings → About:
//  author, website and license rows, the license row opening the bundled
//  license texts, and the notice sentence below the group (author and
//  copyright, license with its additional terms, the right to convey and
//  modify, no warranty). Values come from ``ProjectAttribution``.
//  `SUPPLEMENTAL-TERMS.txt` requires these notices to keep the author
//  attribution and the license notice; wording, place and design are free.
//

import StudIpUI
import SwiftUI

/// Rows for the "About" group: author, website, license. Each row
/// brings the divider above it, since the group's version row comes first.
struct AboutAttributionRows: View {
    var attribution: ProjectAttribution = .current

    /// The app's current UI language, used to pick the website prompt's
    /// language via the `lang` marker.
    @Environment(\.locale) private var locale

    /// The notice sentence set below the About group: author and copyright,
    /// license with the additional terms, the right to convey and modify,
    /// no warranty.
    static func legalNotice(_ attribution: ProjectAttribution = .current) -> LocalizedStringKey {
        "feat.settings.about.notice \(attribution.author) \(attribution.copyrightYear)"
    }

    var body: some View {
        // 1) Author.
        StudAppSettingsDivider()
        HStack {
            Text("feat.settings.about.author.label")
            Spacer()
            Text(verbatim: self.attribution.author)
                .foregroundStyle(StudAppColor.textSecondary)
        }
        .frame(minHeight: HitTarget.minimum)
        .accessibilityElement(children: .combine)

        // 2) Project website (external link). The destination carries the
        // `from=app` marker (plus `lang=en` in English) so the site can show
        // its donation prompt; the row still displays the clean host.
        StudAppSettingsDivider()
        self.externalLink(
            "feat.settings.about.website.label",
            display: self.attribution.websiteDisplay,
            destination: self.attribution.websiteFromApp(
                english: self.locale.language.languageCode?.identifier == "en"
            ),
            hint: "feat.settings.about.website.a11y_hint"
        )

        // 3) License – opens the bundled license texts.
        StudAppSettingsDivider()
        NavigationLink {
            LicenseTextsView(attribution: self.attribution)
        } label: {
            HStack(spacing: Spacing.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("feat.settings.about.license.label")
                        .font(StudAppFont.body)
                        .foregroundStyle(.primary)
                    Text("feat.settings.about.license.value \(self.attribution.licenseIdentifier)")
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: HitTarget.minimum)
            .padding(.vertical, Spacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// A row that opens `destination` in the browser: title, the address
    /// below it, and the external-link symbol.
    private func externalLink(
        _ title: LocalizedStringKey,
        display: String,
        destination: URL,
        hint: LocalizedStringKey
    ) -> some View {
        Link(destination: destination) {
            HStack(spacing: Spacing.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(StudAppFont.body)
                        .foregroundStyle(.primary)
                    Text(verbatim: display)
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
                Spacer()
                Image(systemName: "arrow.up.right.square")
                    .studAppSymbolFont(size: 13, relativeTo: .footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: HitTarget.minimum)
            .padding(.vertical, Spacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(hint))
    }
}

/// List of the bundled license texts.
struct LicenseTextsView: View {
    let attribution: ProjectAttribution

    var body: some View {
        Form {
            Section {
                ForEach(self.attribution.documents) { document in
                    NavigationLink {
                        LicenseDocumentView(document: document)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(LocalizedStringKey(document.titleKey))
                                .font(StudAppFont.body)
                            Text(verbatim: document.fileName)
                                .font(StudAppFont.footnote)
                                .foregroundStyle(StudAppColor.textSecondary)
                        }
                        .frame(minHeight: HitTarget.minimum)
                    }
                }
            } footer: {
                Text("feat.settings.about.license.footer \(self.attribution.author)")
                    .foregroundStyle(StudAppColor.textSecondary)
            }
            .listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
        .background(StudAppColor.background.ignoresSafeArea())
        .studAppPushedNavBar(title: "feat.settings.about.license.title", backTitle: "tab.settings.title")
    }
}

/// Full text of one bundled license file.
struct LicenseDocumentView: View {
    let document: LicenseDocument

    var body: some View {
        ScrollView {
            Text(verbatim: self.document.text() ?? self.document.fileName)
                .font(StudAppFont.footnote)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Spacing.l)
                .padding(.vertical, Spacing.l)
        }
        .background(StudAppColor.background.ignoresSafeArea())
        .studAppPushedNavBar(
            title: LocalizedStringResource(String.LocalizationValue(self.document.titleKey)),
            backTitle: "feat.settings.about.license.title"
        )
    }
}

#if DEBUG
    #Preview("License texts") {
        NavigationStack {
            LicenseTextsView(attribution: .current)
        }
    }
#endif
