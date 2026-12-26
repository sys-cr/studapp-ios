//
//  CalendarSubscribeSheet.swift
//  App / Features / Schedule
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Sheet UI for "subscribe personal calendar".
//
//  Where the app-connect plugin hands the calendar key out (discovery
//  feature `icalKey`) the sheet is a single action: "Subscribe calendar"
//  fetches the key and opens the system dialog. Below it stands the way
//  back – resetting the key stops every subscription built on it.
//
//  Without that feature the three manual steps remain:
//    1) Explanation ("how it works") + Open-Stud.IP-profile button
//    2) Input field for the iCal key (prefilled from keychain)
//    3) "Open in iOS Calendar" → builds the webcal:// URL, iOS
//       system dialog
//
//  No web view inside the app (simpler; the Stud.IP login may
//  already be active in external Safari).
//

import StudIpUI
import SwiftUI

struct CalendarSubscribeSheet: View {
    @Bindable var viewModel: CalendarSubscribeViewModel

    /// Set by the caller (`ScheduleScene`) to close the sheet.
    var onClose: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var showSubscribeError = false
    @State private var isConfirmingReset = false

    var body: some View {
        NavigationStack {
            Form {
                if self.viewModel.isKeyFromStudIp {
                    self.subscribeSection
                    self.resetSection
                } else {
                    if let noticeKey = self.viewModel.noticeMessageKey {
                        Section {
                            Text(LocalizedStringKey(noticeKey))
                                .font(StudAppFont.caption)
                                .foregroundStyle(StudAppColor.textSecondary)
                        }
                    }
                    self.explanationSection
                    self.profileSection
                    self.keySection
                    self.subscribeSection
                }
            }
            .navigationTitle(Text("feat.schedule.subscribe.sheet.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.close", action: self.onClose)
                }
            }
            .alert(
                Text("feat.schedule.subscribe.error.subscribe_failed.title"),
                isPresented: self.$showSubscribeError
            ) {
                Button("common.ok", role: .cancel) {}
            } message: {
                Text("feat.schedule.subscribe.error.subscribe_failed.body")
            }
        }
    }

    // MARK: - Sections

    private var explanationSection: some View {
        Section {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Label {
                    Text("feat.schedule.subscribe.explain.step1")
                } icon: {
                    Text(verbatim: "1.")
                        .font(StudAppFont.body.weight(.bold))
                        .foregroundStyle(StudAppColor.brand)
                }
                Label {
                    Text("feat.schedule.subscribe.explain.step2")
                } icon: {
                    Text(verbatim: "2.")
                        .font(StudAppFont.body.weight(.bold))
                        .foregroundStyle(StudAppColor.brand)
                }
                Label {
                    Text("feat.schedule.subscribe.explain.step3")
                } icon: {
                    Text(verbatim: "3.")
                        .font(StudAppFont.body.weight(.bold))
                        .foregroundStyle(StudAppColor.brand)
                }
            }
            .padding(.vertical, Spacing.xs)
        } header: {
            Text("feat.schedule.subscribe.explain.header")
                .foregroundStyle(StudAppColor.textSecondary)
        }
    }

    private var profileSection: some View {
        Section {
            Button {
                guard let url = viewModel.profileURL else { return }
                self.openURL(url)
            } label: {
                HStack {
                    StudAppIcon(.home2)
                        .frame(width: 22, height: 22)
                        .foregroundStyle(StudAppColor.brand)
                        .accessibilityHidden(true)
                    Text("feat.schedule.subscribe.open_profile.title")
                    Spacer()
                    Image(systemName: "arrow.up.right.square")
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .disabled(self.viewModel.profileURL == nil)
            .accessibilityHint(Text("feat.schedule.subscribe.open_profile.a11y_hint"))
        } footer: {
            Text("feat.schedule.subscribe.open_profile.footer")
                .foregroundStyle(StudAppColor.textSecondary)
        }
    }

    private var keySection: some View {
        Section {
            TextField(
                "feat.schedule.subscribe.key.placeholder",
                text: self.$viewModel.key
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)
            .font(StudAppFont.body.monospacedDigit())
            .accessibilityLabel(Text("feat.schedule.subscribe.key.a11y_label"))

            if let messageKey = viewModel.validationMessageKey {
                Text(LocalizedStringKey(messageKey))
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.dangerOnSurface)
            }
        } header: {
            Text("feat.schedule.subscribe.key.header")
                .foregroundStyle(StudAppColor.textSecondary)
        } footer: {
            Text("feat.schedule.subscribe.key.footer")
                .foregroundStyle(StudAppColor.textSecondary)
        }
    }

    private var subscribeSection: some View {
        Section {
            Button {
                self.triggerSubscribe()
            } label: {
                HStack {
                    StudAppIcon(.schedule)
                        .frame(width: 22, height: 22)
                        .foregroundStyle(.white)
                        .accessibilityHidden(true)
                    Text("feat.schedule.subscribe.action.title")
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                    Image(systemName: "calendar.badge.plus")
                        .foregroundStyle(.white)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 32)
            }
            .listRowBackground(StudAppColor.brand)
            .disabled(self.viewModel.isWorking)
            .accessibilityLabel(Text("feat.schedule.subscribe.action.a11y_label"))
            .accessibilityHint(Text("feat.schedule.subscribe.action.a11y_hint"))

            if let messageKey = viewModel.errorMessageKey {
                Text(LocalizedStringKey(messageKey))
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.dangerOnSurface)
            }
        } header: {
            if self.viewModel.isKeyFromStudIp {
                Text("feat.schedule.subscribe.automatic.header")
                    .foregroundStyle(StudAppColor.textSecondary)
            }
        } footer: {
            // The subscription lives in the system calendar with the key
            // embedded; signing out of the app cannot remove it.
            Text("feat.schedule.subscribe.action.footer")
                .foregroundStyle(StudAppColor.textSecondary)
        }
    }

    /// The way back: the key is a standing read access to the calendar
    /// for whoever holds it, so resetting it has to be reachable.
    private var resetSection: some View {
        Section {
            Button(role: .destructive) {
                self.isConfirmingReset = true
            } label: {
                Text("feat.schedule.subscribe.reset.title")
            }
            .disabled(self.viewModel.isWorking)
            .accessibilityHint(Text("feat.schedule.subscribe.reset.a11y_hint"))
            .confirmationDialog(
                "feat.schedule.subscribe.reset.confirm.title",
                isPresented: self.$isConfirmingReset,
                titleVisibility: .visible
            ) {
                Button("feat.schedule.subscribe.reset.title", role: .destructive) {
                    Task { await self.viewModel.resetKey() }
                }
                Button("common.cancel", role: .cancel) {}
            } message: {
                Text("feat.schedule.subscribe.reset.confirm.message")
            }

            if self.viewModel.isKeyReset {
                Label("feat.schedule.subscribe.reset.done", systemImage: "checkmark.circle")
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
        } footer: {
            Text("feat.schedule.subscribe.reset.footer")
                .foregroundStyle(StudAppColor.textSecondary)
        }
    }

    // MARK: - Actions

    /// Saves the key in the keychain (with validation), builds the
    /// webcal:// URL and hands it to `openURL`. The
    /// system `Calendar.app` then shows the subscribe dialog.
    private func triggerSubscribe() {
        guard self.viewModel.isKeyFromStudIp == false else {
            Task {
                guard let url = await viewModel.subscriptionFromStudIp() else { return }
                self.open(url)
            }
            return
        }
        guard self.viewModel.saveKeyToKeychain() else { return }
        guard let url = viewModel.makeWebcalURL() else {
            self.showSubscribeError = true
            return
        }
        self.open(url)
    }

    private func open(_ url: URL) {
        self.openURL(url) { didOpen in
            if didOpen {
                self.onClose()
            } else {
                self.showSubscribeError = true
            }
        }
    }
}
