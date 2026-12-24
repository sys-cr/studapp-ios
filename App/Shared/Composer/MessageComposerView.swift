//
//  MessageComposerView.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Compose sheet for Stud.IP messages (plain text and replies).
//
//  Layout (compact width 375 pt):
//    - NavigationStack (dedicated sheet)
//    - Toolbar: "Cancel" (leading) + "Send" (trailing, disabled
//      until subject + body + recipient are filled)
//    - Recipient picker – chip row at the top, below it a search
//      field + suggestion list (debounced, >= 3 chars)
//    - Subject – TextField
//    - Body – TextEditor
//    - Send spinner overlays the sheet during `sending`
//    - Errors shown as `.alert`
//
//  Hit targets >= 44 pt (Apple HIG).
//  Status is not conveyed by color alone – the "Send" button is
//  simultaneously disabled AND drawn with reduced opacity, plus the
//  VoiceOver trait `.isDisabled`.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct MessageComposerView: View {
    @Bindable var viewModel: MessageComposerViewModel

    /// Fired when the user taps "Cancel" or the message was sent
    /// successfully. The caller closes its sheet item and may trigger
    /// a `messagesVM.load()` re-sync.
    let onClose: () -> Void

    /// Auto-focus when the sheet opens. Three slots: recipient
    /// search, subject, body. UX logic:
    ///   - "Reply": subject + recipient are prefilled -> the body
    ///     editor gets focus so the user can type right away.
    ///   - "New message": the recipient search gets focus because it
    ///     is the first empty required field in read order
    ///     (analogous to the iOS Mail "To:" auto-focus).
    private enum FocusedField: Hashable {
        case recipientSearch, subject, body
    }

    @FocusState private var focusedField: FocusedField?

    @State private var confirmingDiscard = false

    var body: some View {
        NavigationStack {
            Form {
                self.recipientSection
                self.subjectSection
                self.bodySection
            }
            .formStyle(.grouped)
            // CD pass: the gray system-form background is
            // swapped for the app's brand background + a soft aurora
            // wash at the top of the sheet, so the composer feels part
            // of the same visual family as the rest of the app instead
            // of a system Form bolted onto a sheet.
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
            .navigationTitle(Text(self.navigationTitleKey))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { self.toolbarContent }
            .toolbarBackground(.regularMaterial, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .overlay { self.sendingOverlay }
            .alert(
                Text("feat.messages.composer.error.title"),
                isPresented: .init(
                    get: { self.isShowingErrorAlert },
                    set: { newValue in
                        if newValue == false { self.viewModel.dismissError() }
                    }
                ),
                actions: {
                    Button("common.ok", role: .cancel) {
                        self.viewModel.dismissError()
                    }
                },
                message: { if let key = self.errorMessageKey { Text(key) } }
            )
            .task {
                await self.viewModel.prefillReplyRecipient()
                // Auto-focus after the sheet opens. We set the field
                // AFTER `prefillReplyRecipient` (which mutates VM
                // state and can trigger re-renders that would wipe
                // out an earlier focus).
                // Reply prefills the recipient → focus the body so the
                // user can start typing. Forward prefills the body and
                // leaves the recipient list empty → focus the recipient
                // search. New message → focus the recipient search.
                let hasPrefilledRecipient = self.viewModel.replyContext != nil
                self.focusedField = hasPrefilledRecipient ? .body : .recipientSearch
            }
            .onChange(of: self.viewModel.sendState) { _, newValue in
                if case .sent = newValue { self.onClose() }
            }
        }
        // A swipe would drop the draft without the question cancel asks.
        .interactiveDismissDisabled(self.viewModel.isSending || self.viewModel.hasUnsavedText)
    }

    // MARK: - Sections

    private var recipientSection: some View {
        Section {
            // Already selected recipients as a chip row.
            if !self.viewModel.recipients.isEmpty {
                FlowLayout(spacing: Spacing.xs) {
                    ForEach(self.viewModel.recipients) { recipient in
                        self.recipientChip(for: recipient)
                    }
                }
                .padding(.vertical, Spacing.xxs)
            }

            // Search field.
            TextField(
                "feat.messages.composer.recipients.search.placeholder",
                text: self.$viewModel.searchQuery
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)
            .focused(self.$focusedField, equals: .recipientSearch)
            .onChange(of: self.viewModel.searchQuery) { _, _ in
                self.viewModel.searchQueryChanged()
            }
            .accessibilityLabel(Text("feat.messages.composer.recipients.search.a11y_label"))

            // Suggestion list / hints.
            if self.viewModel.searchInProgress {
                HStack(spacing: Spacing.s) {
                    ProgressView().controlSize(.small)
                    Text("feat.messages.composer.recipients.searching")
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
                .accessibilityElement(children: .combine)
            } else if self.viewModel.searchQueryTooShort, !self.viewModel.searchQuery.isEmpty {
                Text("feat.messages.composer.recipients.too_short")
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
            } else if self.viewModel.searchFailed {
                Text("feat.messages.composer.recipients.search_failed")
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
            } else if self.viewModel.searchResults.isEmpty,
                      !self.viewModel.searchQueryTooShort,
                      !self.viewModel.searchQuery.isEmpty {
                Text("feat.messages.composer.recipients.no_results")
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
            } else {
                ForEach(self.viewModel.searchResults) { user in
                    Button {
                        self.viewModel.addRecipient(user)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: user.formattedName)
                                .font(StudAppFont.body)
                                .foregroundStyle(.primary)
                            if user.username.isEmpty == false {
                                Text(verbatim: user.username)
                                    .font(StudAppFont.caption)
                                    .foregroundStyle(StudAppColor.textSecondary)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("feat.messages.composer.recipients.add_hint"))
                }
            }
        } header: {
            Text("feat.messages.composer.recipients.header")
                .foregroundStyle(StudAppColor.textSecondary)
        } footer: {
            Text("feat.messages.composer.recipients.footer")
                .foregroundStyle(StudAppColor.textSecondary)
        }
    }

    private var subjectSection: some View {
        Section {
            TextField(
                "feat.messages.composer.subject.placeholder",
                text: self.$viewModel.subject
            )
            .focused(self.$focusedField, equals: .subject)
        } header: {
            Text("feat.messages.composer.subject.header")
                .foregroundStyle(StudAppColor.textSecondary)
        }
    }

    private var bodySection: some View {
        Section {
            TextEditor(text: self.$viewModel.body)
                .frame(minHeight: 180)
                .focused(self.$focusedField, equals: .body)
                .accessibilityLabel(Text("feat.messages.composer.body.a11y_label"))
        } header: {
            Text("feat.messages.composer.body.header")
                .foregroundStyle(StudAppColor.textSecondary)
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("common.cancel") {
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
            Button("feat.messages.composer.send") {
                Task { await self.viewModel.send() }
            }
            .disabled(!self.viewModel.canSend)
            // Status not conveyed by color alone; the VoiceOver trait
            // is derived automatically from `.disabled`.
            .opacity(self.viewModel.canSend ? 1.0 : 0.5)
        }
    }

    // MARK: - Helpers

    @ViewBuilder
    private var sendingOverlay: some View {
        if self.viewModel.isSending {
            ZStack {
                Color.black.opacity(0.15).ignoresSafeArea()
                VStack(spacing: Spacing.m) {
                    ProgressView()
                    Text("feat.messages.composer.sending")
                        .font(StudAppFont.subheadline)
                        .foregroundStyle(.primary)
                }
                .padding(Spacing.l)
                .studAppMaterialBackground(.regular, in: RoundedRectangle(cornerRadius: 14))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text("feat.messages.composer.sending"))
        }
    }

    private func recipientChip(for recipient: UserSummary) -> some View {
        HStack(spacing: Spacing.xs) {
            Text(verbatim: recipient.formattedName)
                .font(StudAppFont.subheadline)
                .lineLimit(1)
            Button {
                self.viewModel.removeRecipient(recipient)
            } label: {
                Image(systemName: "xmark")
                    .studAppSymbolFont(size: 11, weight: .semibold, relativeTo: .caption2)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .padding(6)
                    // Glyph stays chip-sized, the tappable area does not.
                    .frame(minWidth: HitTarget.minimum, minHeight: HitTarget.minimum)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("feat.messages.composer.recipients.remove_a11y_label"))
        }
        .padding(.leading, Spacing.s)
        .padding(.trailing, Spacing.xxs)
        .padding(.vertical, 4)
        .background(StudAppColor.brand.opacity(0.10), in: Capsule())
        .foregroundStyle(.primary)
    }

    private var navigationTitleKey: LocalizedStringKey {
        if self.viewModel.replyContext != nil {
            return "feat.messages.composer.title.reply"
        }
        if self.viewModel.forwardContext != nil {
            return "feat.messages.composer.title.forward"
        }
        return "feat.messages.composer.title.new"
    }

    private var isShowingErrorAlert: Bool {
        if case .failed = self.viewModel.sendState { return true }
        return false
    }

    private var errorMessageKey: LocalizedStringKey? {
        if case let .failed(key) = viewModel.sendState {
            return LocalizedStringKey(key)
        }
        return nil
    }
}

// MARK: - Flow layout (chip wrap)

/// Minimal wrap container – breaks the recipient chips onto new
/// rows once the width is no longer sufficient. Deliberately kept
/// small (lean code, one concrete use).
private struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if rowWidth + size.width > maxWidth {
                totalHeight += rowHeight + self.spacing
                rowWidth = size.width + self.spacing
                rowHeight = size.height
            } else {
                rowWidth += size.width + self.spacing
                rowHeight = max(rowHeight, size.height)
            }
        }
        return CGSize(width: maxWidth, height: totalHeight + rowHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + self.spacing
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: x, y: y),
                proposal: ProposedViewSize(size)
            )
            x += size.width + self.spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Previews

#Preview("Empty") {
    let vm = MessageComposerViewModel()
    return MessageComposerView(viewModel: vm, onClose: {})
}

#Preview("Reply (prefilled)") {
    let vm = MessageComposerViewModel(
        initialSubject: "Re: Klausurplan",
        initialBody: "",
        initialRecipients: [
            UserSummary(
                id: "u-42",
                orgId: "dev",
                username: "dozent",
                formattedName: "Prof. Dr. Max Mustermann"
            )
        ]
    )
    return MessageComposerView(viewModel: vm, onClose: {})
}

#Preview("Filled (canSend)") {
    let vm = MessageComposerViewModel(
        initialSubject: "Frage zur Übung 4",
        initialBody: "Liebe Frau Müller,\n\nich habe eine Frage zur Aufgabe 3 …",
        initialRecipients: [
            UserSummary(
                id: "u-1",
                orgId: "dev",
                username: "tutor",
                formattedName: "Lisa Müller"
            )
        ]
    )
    return MessageComposerView(viewModel: vm, onClose: {})
}

#Preview("Sending") {
    let vm = MessageComposerViewModel(
        initialSubject: "Frage",
        initialBody: "Body",
        initialRecipients: [
            UserSummary(
                id: "u-1",
                orgId: "dev",
                username: "tutor",
                formattedName: "Lisa Müller"
            )
        ],
        initialSendState: .sending
    )
    return MessageComposerView(viewModel: vm, onClose: {})
}

#Preview("Error (rate limit)") {
    let vm = MessageComposerViewModel(
        initialSubject: "Frage",
        initialBody: "Body",
        initialRecipients: [
            UserSummary(
                id: "u-1",
                orgId: "dev",
                username: "tutor",
                formattedName: "Lisa Müller"
            )
        ],
        initialSendState: .failed("feat.messages.composer.error.rate_limit")
    )
    return MessageComposerView(viewModel: vm, onClose: {})
}

#Preview("Dynamic Type XXL") {
    let vm = MessageComposerViewModel()
    return MessageComposerView(viewModel: vm, onClose: {})
        .environment(\.dynamicTypeSize, .accessibility3)
}

#Preview("Dark Mode") {
    let vm = MessageComposerViewModel()
    return MessageComposerView(viewModel: vm, onClose: {})
        .preferredColorScheme(.dark)
}
