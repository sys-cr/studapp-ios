//
//  AppearanceSettingsView.swift
//  App / Features / Settings
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Settings subpage "Appearance": light/dark mode of the app, the colour
//  scheme and the low-barrier mode. The school's scheme and Aurora span
//  the full width, the others sit in rows of two (one at accessibility
//  text sizes). Every choice applies at once.
//

import StudIpUI
import SwiftUI

struct AppearanceSettingsView: View {
    @Environment(ColorSchemeProvider.self) private var provider

    /// Read by `RootView`, which applies it to the whole app.
    @AppStorage(AppColorSchemeOverride.storageKey)
    private var appearanceOverrideRaw: String = AppColorSchemeOverride.system.rawValue

    @AppStorage(AccessibilityMode.storageKey) private var lowBarrierMode = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                self.modeBlock
                self.schemeBlock
                self.lowBarrierBlock
            }
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.m)
        }
        .background(StudAppColor.background)
        .studAppPushedNavBar(title: "feat.settings.appearance.header", backTitle: "tab.settings.title")
    }

    private var modeBlock: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            StudAppSectionHeading("feat.settings.appearance.label")
                .padding(.horizontal, Spacing.xs)
            Picker(selection: self.$appearanceOverrideRaw) {
                ForEach(AppColorSchemeOverride.allCases, id: \.rawValue) { option in
                    Text(option.displayKey).tag(option.rawValue)
                }
            } label: {
                Text("feat.settings.appearance.label")
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("settings.appearance.mode")
            Text("feat.settings.appearance.footer")
                .font(StudAppFont.caption)
                .foregroundStyle(StudAppColor.textSecondary)
                .padding(.horizontal, Spacing.xs)
        }
    }

    private var schemeBlock: some View {
        let choices = self.provider.choices
        return VStack(alignment: .leading, spacing: Spacing.s) {
            StudAppSectionHeading("feat.settings.color_scheme.label")
                .padding(.horizontal, Spacing.xs)
            ForEach(choices.filter(Self.isWide)) { self.card($0) }
            StudAppTileGrid {
                ForEach(choices.filter { !Self.isWide($0) }) { self.card($0) }
            }
            Text("feat.settings.color_scheme.footer")
                .font(StudAppFont.caption)
                .foregroundStyle(StudAppColor.textSecondary)
                .padding(.horizontal, Spacing.xs)
        }
    }

    private var lowBarrierBlock: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Toggle(isOn: self.$lowBarrierMode) {
                Label {
                    Text("feat.settings.accessibility.low_barrier.label")
                } icon: {
                    Image(systemName: "figure.arms.open")
                        .foregroundStyle(StudAppColor.accentOnSoft)
                }
            }
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.m)
            .studAppAuroraRim()
            .accessibilityIdentifier("settings.toggle.low_barrier")
        }
    }

    private func card(_ scheme: StudAppColorScheme) -> some View {
        Button {
            self.provider.select(scheme.id)
        } label: {
            StudAppColorSchemeCard(
                scheme: scheme,
                name: Text(LocalizedStringKey(Self.stringKey(scheme.id, "name"))),
                detail: Text(LocalizedStringKey(Self.stringKey(scheme.id, "detail"))),
                isSelected: scheme.id == self.provider.active.id
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.color_scheme.\(scheme.id)")
    }

    /// The school's scheme and Aurora are the two defaults and get full width.
    private nonisolated static func isWide(_ scheme: StudAppColorScheme) -> Bool {
        scheme.id == StudAppColorScheme.locationID || scheme.id == StudAppColorScheme.aurora.id
            || scheme.id == StudAppColorScheme.studip.id
    }

    /// String-catalog key of a scheme's `name` or `detail`. Built as a
    /// String: interpolating straight into a `LocalizedStringKey` turns the
    /// id into a `%@` placeholder, the lookup misses and the raw key shows.
    static func stringKey(_ id: String, _ part: String) -> String {
        "feat.settings.color_scheme.\(id).\(part)"
    }
}
