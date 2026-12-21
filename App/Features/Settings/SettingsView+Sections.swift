//
//  SettingsView+Sections.swift
//  App / Features / Settings
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Sections of ``SettingsView`` below the settings links: legal and data,
//  account, about (version, author, source, license). Pure presentation –
//  every section reads state from the parent struct and routes actions
//  back through its action helpers.
//

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

extension SettingsView {
    var accountSection: some View {
        StudAppSettingsGroup("feat.settings.account.header", footer: "feat.settings.logout.footer") {
            Button {
                self.showSwitchOrgConfirm = true
            } label: {
                HStack(spacing: Spacing.s) {
                    InstitutionLogo(source: self.institutionLogo, loader: self.logoLoader)
                    Text("feat.settings.switch_org.button")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: HitTarget.minimum)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(self.isLoggingOut || self.isResetting)
            .accessibilityLabel("feat.settings.switch_org.a11y_label")
            .accessibilityHint("feat.settings.switch_org.a11y_hint")

            StudAppSettingsDivider()

            Button(role: .destructive) {
                self.showLogoutConfirm = true
            } label: {
                HStack(spacing: Spacing.s) {
                    if self.isLoggingOut {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .accessibilityHidden(true)
                    }
                    Text("feat.settings.logout.button")
                }
                .foregroundStyle(StudAppColor.dangerOnSurface)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: HitTarget.minimum)
            }
            .buttonStyle(.plain)
            .disabled(self.isLoggingOut || self.isResetting)
            .accessibilityLabel("feat.settings.logout.a11y_label")
        }
    }

    /// The user's data in natural order: export first (GDPR Art. 15 + 20),
    /// then delete (GDPR Art. 17).
    @ViewBuilder var dataRows: some View {
        // GDPR data export. Two formats offered side by side
        // because Art. 15 (right of access, human-readable) and
        // Art. 20 (data portability, machine-readable) want
        // different shapes:
        //   - PDF – app corporate-design styling, table of contents, the
        //     legal "what is *not* included" cover page. The
        //     glance-friendly read.
        //   - JSON – pretty-printed, sorted keys, ISO-8601 dates.
        //     The diff-friendly, importable shape.
        // Both surfaces share the same `ExportBundle`, so the
        // content is identical – only the presentation differs.
        self.dsgvoExportButton(
            format: .pdf,
            systemImage: "doc.richtext",
            titleKey: "feat.settings.data.dsgvo_export.pdf.title",
            subtitleKey: "feat.settings.data.dsgvo_export.pdf.subtitle",
            a11yHintKey: "feat.settings.data.dsgvo_export.pdf.a11y_hint"
        )
        StudAppSettingsDivider()
        self.dsgvoExportButton(
            format: .json,
            systemImage: "curlybraces.square",
            titleKey: "feat.settings.data.dsgvo_export.json.title",
            subtitleKey: "feat.settings.data.dsgvo_export.json.subtitle",
            a11yHintKey: "feat.settings.data.dsgvo_export.json.a11y_hint"
        )
        // Undo for "Hide person" in Blubber and messages; only there once
        // someone is hidden.
        if let currentOrgId {
            HiddenAuthorsRow(orgId: currentOrgId)
        }
        StudAppSettingsDivider()
        Button(role: .destructive) {
            self.showHardResetConfirm = true
        } label: {
            HStack(spacing: Spacing.s) {
                if self.isResetting {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "trash")
                        .accessibilityHidden(true)
                }
                Text("feat.settings.hard_reset.button")
            }
            .foregroundStyle(StudAppColor.dangerOnSurface)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: HitTarget.minimum)
        }
        .buttonStyle(.plain)
        .disabled(self.isLoggingOut || self.isResetting || self.performHardReset == nil)
        .accessibilityLabel("feat.settings.hard_reset.a11y_label")
        .accessibilityHint("feat.settings.hard_reset.a11y_hint")
    }

    /// Single row in the data section that triggers a GDPR export for
    /// the given `format`. Layout is identical between PDF and JSON;
    /// only the icon, title, subtitle and a11y hint differ.
    func dsgvoExportButton(
        format: ExportFormat,
        systemImage: String,
        titleKey: LocalizedStringKey,
        subtitleKey: LocalizedStringKey,
        a11yHintKey: LocalizedStringKey
    ) -> some View {
        Button {
            Task { await self.runDSGVOExport(format: format) }
        } label: {
            HStack(spacing: Spacing.m) {
                if self.isExportingData {
                    ProgressView().controlSize(.small).frame(width: 32)
                } else {
                    StudAppIconTile(.systemImage(systemImage))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(titleKey)
                        .font(StudAppFont.body)
                    Text(subtitleKey)
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                    if format == .pdf, let exportProgress {
                        ProgressView(value: exportProgress)
                            .progressViewStyle(.linear)
                            .tint(StudAppColor.brand)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: HitTarget.minimum)
            .padding(.vertical, Spacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(self.isExportingData || self.dsgvoExporter == nil || self.currentOrgId == nil)
        .accessibilityHint(Text(a11yHintKey))
    }

    var aboutSection: some View {
        StudAppSettingsGroup("feat.settings.about.header", footer: AboutAttributionRows.legalNotice()) {
            HStack {
                Text("feat.settings.about.version.label")
                Spacer()
                Text(verbatim: Self.appVersionString)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .monospacedDigit()
                    .accessibilityLabel(Text(verbatim: "Stud.App " + Self.appVersionString))
            }
            .frame(minHeight: HitTarget.minimum)
            .accessibilityElement(children: .combine)

            // Author, website and license; with the footer they form
            // the legal notices that SUPPLEMENTAL-TERMS.txt asks to keep.
            AboutAttributionRows()
        }
    }

    /// "Legal & data": privacy policy, imprint and the accessibility report
    /// (in that order), then the GDPR export and "Delete all local data".
    var legalSection: some View {
        StudAppSettingsGroup("feat.settings.legal_data.header", footer: "feat.settings.hard_reset.footer") {
            NavigationLink {
                PrivacyPolicyView(institutionPrivacyURL: self.institutionPrivacyURL)
            } label: {
                StudAppSettingsLinkLabel("feat.settings.legal.privacy.link", symbol: .systemImage("lock.shield"))
            }
            .buttonStyle(.plain)
            StudAppSettingsDivider()
            // The imprint of the project website.
            Link(destination: .assert("https://studapp2.de/impressum.html")) {
                StudAppSettingsLinkLabel("feat.settings.legal.imprint.link", symbol: .systemImage("info.circle"))
            }
            .buttonStyle(.plain)
            StudAppSettingsDivider()
            // Required by the BFSG: explanation plus a mail to report barriers.
            NavigationLink {
                AccessibilityReportView()
            } label: {
                StudAppSettingsLinkLabel(
                    "feat.settings.legal.accessibility.title",
                    summary: Text("feat.settings.legal.accessibility.subtitle"),
                    symbol: .systemImage("figure.roll")
                )
            }
            .buttonStyle(.plain)
            StudAppSettingsDivider()
            self.dataRows
        }
    }
}
