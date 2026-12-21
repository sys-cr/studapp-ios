//
//  LecturerComposerView.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Sheet UI for the lecturer-broadcast composer. Drives
//  ``LecturerComposerViewModel`` through edit → send → confirmation
//  for Rundmail, a new announcement, and changing an existing one.
//
//  Visual contract follows the message composer:
//    - NavigationStack host with the aurora-wash background.
//    - Toolbar with cancel (leading) + primary send (trailing).
//    - Subject + Body sections plus a mode-specific info row
//      (recipient count for Rundmail, expiry toggle + date picker
//      for announcements).
//    - Sending overlay (spinner + label) during the roundtrip.
//    - Error alert wraps `LecturerCommunicationError` translations.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct LecturerComposerView: View {
    @Bindable var viewModel: LecturerComposerViewModel

    /// Fired when the user taps "Cancel" or the send succeeded. The
    /// host closes its `.sheet(item:)` binding.
    let onClose: () -> Void

    private enum FocusedField: Hashable {
        case subject, body
    }

    @FocusState private var focusedField: FocusedField?

    @State private var confirmingDiscard = false

    var body: some View {
        NavigationStack {
            Form {
                self.contextSection
                self.subjectSection
                self.bodySection
                if self.viewModel.mode.isAnnouncement {
                    self.expirySection
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background {
                ZStack(alignment: .top) {
                    StudAppColor.background
                    StudAppGradient.band
                        .opacity(StudAppAuroraWash.sheetTop)
                        .frame(height: 180)
                        .blur(radius: 18)
                        .allowsHitTesting(false)
                }
                .ignoresSafeArea()
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(Text(self.viewModel.copy.titleKey))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { self.toolbarContent }
            .toolbarBackground(.regularMaterial, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .overlay { self.sendingOverlay }
            .alert(
                Text(self.viewModel.errorTitleKey),
                isPresented: .init(
                    get: { self.isShowingErrorAlert },
                    set: { _ in }
                ),
                actions: { self.errorActions },
                message: { if let key = self.errorMessageKey { Text(key) } }
            )
            .onChange(of: self.viewModel.sendState) { _, newValue in
                if case .sentSuccess = newValue { self.onClose() }
            }
            .task {
                if self.viewModel.mode == .editAnnouncement {
                    await self.viewModel.prepareForEditing()
                }
                // Default focus: subject field. Body comes second.
                self.focusedField = .subject
            }
        }
        // A swipe would drop the draft without the question cancel asks.
        .interactiveDismissDisabled(self.viewModel.isSending || self.viewModel.hasUnsavedText)
    }

    // MARK: - Sections

    /// Pinned context row – explains which course the broadcast goes
    /// to. Course title can be long; we cap at 2 lines so the row
    /// doesn't blow up on long lecture titles.
    private var contextSection: some View {
        Section {
            HStack(alignment: .top, spacing: Spacing.s) {
                Image(systemName: self.modeIcon)
                    .studAppSymbolFont(size: 18, weight: .semibold, relativeTo: .body)
                    .foregroundStyle(StudAppColor.brand)
                    .frame(width: 24, alignment: .center)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(self.viewModel.copy.hintKey)
                        .font(StudAppFont.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(verbatim: self.viewModel.courseTitle)
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, Spacing.xxs)
            .accessibilityElement(children: .combine)
        }
    }

    private var subjectSection: some View {
        Section {
            TextField(
                String(localized: self.viewModel.copy.subjectPlaceholderKey),
                text: self.$viewModel.subject,
                axis: .horizontal
            )
            .textInputAutocapitalization(.sentences)
            .submitLabel(.next)
            .onSubmit { self.focusedField = .body }
            .focused(self.$focusedField, equals: .subject)
            .frame(minHeight: HitTarget.minimum - Spacing.s)
            .accessibilityIdentifier("feat.courses.lecturer_composer.subject")
        } header: {
            self.fieldHeader("feat.courses.lecturer_composer.section.subject")
        }
    }

    /// Field section header – deliberately prominent (primary, semibold, no
    /// upper-casing) so it reads clearly as a label and stands apart from the
    /// `.secondary` placeholder text inside the field below.
    private func fieldHeader(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(StudAppFont.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .textCase(nil)
    }

    private var bodySection: some View {
        Section {
            TextEditor(text: self.$viewModel.body)
                .frame(minHeight: 160)
                .focused(self.$focusedField, equals: .body)
                .accessibilityIdentifier("feat.courses.lecturer_composer.body")
                .overlay(alignment: .topLeading) {
                    if self.viewModel.body.isEmpty {
                        Text(self.viewModel.copy.bodyPlaceholderKey)
                            .foregroundStyle(StudAppColor.textSecondary)
                            .padding(.top, Spacing.s)
                            .padding(.leading, Spacing.xs + 1)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
        } header: {
            self.fieldHeader("feat.courses.lecturer_composer.section.body")
        } footer: {
            if self.viewModel.bodyIsRichText {
                Text("feat.courses.lecturer_composer.edit.rich_text_hint")
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
        }
    }

    @ViewBuilder
    private var expirySection: some View {
        if self.viewModel.mode == .editAnnouncement {
            self.editExpirySection
        } else {
            self.newExpirySection
        }
    }

    /// An existing announcement always has an end in Stud.IP, so editing
    /// shows the date alone, without the "set expiry" toggle.
    private var editExpirySection: some View {
        Section {
            DatePicker(
                "feat.courses.lecturer_composer.expiry.date.label",
                selection: Binding<Date>(
                    get: { self.viewModel.expiresAt ?? self.viewModel.earliestExpiry },
                    set: { self.viewModel.expiresAt = $0 }
                ),
                in: self.viewModel.earliestExpiry...,
                displayedComponents: [.date]
            )
            .accessibilityIdentifier("feat.courses.lecturer_composer.expiry.picker")
        } header: {
            self.fieldHeader("feat.courses.lecturer_composer.section.expiry")
        } footer: {
            Text("feat.courses.lecturer_composer.edit.expiry.footer")
                .font(StudAppFont.footnote)
                .foregroundStyle(StudAppColor.textSecondary)
        }
    }

    private var newExpirySection: some View {
        Section {
            Toggle(isOn: self.$viewModel.hasExpiry) {
                Text("feat.courses.lecturer_composer.expiry.toggle")
                    .font(StudAppFont.subheadline)
            }
            .tint(StudAppColor.brand)
            .accessibilityIdentifier("feat.courses.lecturer_composer.expiry.toggle")

            if self.viewModel.hasExpiry {
                DatePicker(
                    "feat.courses.lecturer_composer.expiry.date.label",
                    selection: Binding<Date>(
                        get: { self.viewModel.expiresAt ?? Date().addingTimeInterval(7 * 24 * 3_600) },
                        set: { self.viewModel.expiresAt = $0 }
                    ),
                    in: Date()...,
                    displayedComponents: [.date]
                )
                .accessibilityIdentifier("feat.courses.lecturer_composer.expiry.picker")
            }
        } header: {
            self.fieldHeader("feat.courses.lecturer_composer.section.expiry")
        } footer: {
            Text("feat.courses.lecturer_composer.expiry.footer")
                .font(StudAppFont.footnote)
                .foregroundStyle(StudAppColor.textSecondary)
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("common.cancel") {
                if self.viewModel.isSending { return }
                if self.viewModel.hasUnsavedText {
                    self.confirmingDiscard = true
                } else {
                    self.onClose()
                }
            }
            .disabled(self.viewModel.isSending)
            .confirmationDialog(
                "feat.messages.composer.discard.title",
                isPresented: self.$confirmingDiscard,
                titleVisibility: .visible
            ) {
                Button("feat.messages.composer.discard.confirm", role: .destructive) { self.onClose() }
                Button("feat.messages.composer.discard.keep", role: .cancel) {}
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button(self.viewModel.copy.sendButtonKey) {
                Task { await self.viewModel.send() }
            }
            .disabled(!self.viewModel.canSend)
            .opacity(self.viewModel.canSend ? 1.0 : 0.5)
            .accessibilityIdentifier("feat.courses.lecturer_composer.send")
        }
    }

    // MARK: - Overlay

    @ViewBuilder
    private var sendingOverlay: some View {
        if self.viewModel.sendState == .loading {
            self.progressOverlay("feat.courses.lecturer_composer.edit.loading")
        } else if self.viewModel.isSending {
            self.progressOverlay(self.viewModel.copy.sendingLabelKey)
        }
    }

    private func progressOverlay(_ label: LocalizedStringResource) -> some View {
        ZStack {
            Color.black.opacity(0.2).ignoresSafeArea()
            VStack(spacing: Spacing.m) {
                ProgressView()
                    .controlSize(.large)
                    .tint(StudAppColor.brand)
                Text(label)
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(.primary)
            }
            .padding(Spacing.l)
            .studAppMaterialBackground(.thin, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(label))
    }

    // MARK: - Error alert

    /// Retry when the failure is temporary. A load that failed for good
    /// leaves nothing to edit, so its alert closes the composer; a failed
    /// save keeps the draft open.
    @ViewBuilder
    private var errorActions: some View {
        if self.viewModel.failureIsRetryable {
            Button("feat.courses.lecturer_composer.edit.retry") {
                Task { await self.viewModel.retry() }
            }
            Button("common.cancel", role: .cancel) { self.acknowledgeError() }
        } else {
            Button("common.ok", role: .cancel) { self.acknowledgeError() }
        }
    }

    private func acknowledgeError() {
        let nothingLoaded = self.viewModel.editing.map { $0.original == nil } ?? false
        self.viewModel.dismissError()
        if nothingLoaded { self.onClose() }
    }

    // MARK: - Computed

    private var modeIcon: String {
        switch self.viewModel.mode {
        case .massMail: "envelope.badge"
        case .announcement: "megaphone"
        case .editAnnouncement: "square.and.pencil"
        }
    }

    private var isShowingErrorAlert: Bool {
        if case .failed = self.viewModel.sendState { return true }
        return false
    }

    private var errorMessageKey: LocalizedStringKey? {
        if case let .failed(messageKey, _) = self.viewModel.sendState {
            return LocalizedStringKey(messageKey)
        }
        return nil
    }
}

/// Convenience to keep the toolbar disabled state readable.
extension LecturerComposerViewModel {
    var isSending: Bool {
        if case .sending = self.sendState { return true }
        return false
    }
}

// MARK: - Previews

#if DEBUG

    #Preview("Rundmail – editing") {
        LecturerComposerView(
            viewModel: LecturerComposerViewModel(
                mode: .massMail,
                courseTitle: "American Studies II"
            ),
            onClose: {}
        )
    }

    #Preview("Ankündigung – editing") {
        LecturerComposerView(
            viewModel: LecturerComposerViewModel(
                mode: .announcement,
                courseTitle: "American Studies II",
                initialSubject: "Ausfall am Dienstag",
                initialBody: "Liebe Studierende,\n\ndie Sitzung am Dienstag entfällt krankheitsbedingt."
            ),
            onClose: {}
        )
    }

    #Preview("Rundmail – sending") {
        LecturerComposerView(
            viewModel: LecturerComposerViewModel(
                mode: .massMail,
                courseTitle: "American Studies II",
                initialSubject: "Erinnerung Abgabefrist",
                initialBody: "Bitte denken Sie an die Abgabe bis Sonntag 23:59.",
                initialState: .sending
            ),
            onClose: {}
        )
    }

    #Preview("Ankündigung – error") {
        LecturerComposerView(
            viewModel: LecturerComposerViewModel(
                mode: .announcement,
                courseTitle: "American Studies II",
                initialSubject: "Ausfall",
                initialBody: "Vorlesung entfällt.",
                initialState: .failed(messageKey: "feat.courses.lecturer_composer.error.network", partialDelivered: nil)
            ),
            onClose: {}
        )
    }

    #Preview("Dark – Rundmail") {
        LecturerComposerView(
            viewModel: LecturerComposerViewModel(
                mode: .massMail,
                courseTitle: "American Studies II"
            ),
            onClose: {}
        )
        .preferredColorScheme(.dark)
    }

#endif
