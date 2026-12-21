//
//  AnnouncementActionsView.swift
//  App / Features / Announcements
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The SwiftUI side of ``AnnouncementActionsModel``: the two menu
//  entries, and a modifier that hosts the edit composer sheet, the
//  delete confirmation, the progress overlay and the failure alert.
//

import StudIpCore
import StudIpUI
import SwiftUI

/// "Edit" and "Delete" entries for a menu or context menu.
struct AnnouncementActionButtons: View {
    let model: AnnouncementActionsModel
    let announcement: Announcement

    var body: some View {
        Button {
            self.model.edit(self.announcement)
        } label: {
            Label("feat.announcements.manage.edit", systemImage: "square.and.pencil")
        }
        .accessibilityIdentifier("feat.announcements.manage.edit")
        Button(role: .destructive) {
            self.model.requestDelete(self.announcement)
        } label: {
            Label("feat.announcements.manage.delete", systemImage: "trash")
        }
        .accessibilityIdentifier("feat.announcements.manage.delete")
    }
}

extension View {
    /// Hosts the edit composer and the delete flow of `model`; a `nil`
    /// model leaves the view untouched.
    @ViewBuilder
    func announcementActions(_ model: AnnouncementActionsModel?) -> some View {
        if let model {
            self.modifier(AnnouncementActionsModifier(model: model))
        } else {
            self
        }
    }
}

private struct AnnouncementActionsModifier: ViewModifier {
    @Bindable var model: AnnouncementActionsModel

    func body(content: Content) -> some View {
        content
            .sheet(item: self.$model.composer) { composer in
                LecturerComposerView(viewModel: composer, onClose: {
                    self.model.composerClosed(composer)
                })
            }
            .confirmationDialog(
                "feat.announcements.manage.delete.confirm.title",
                isPresented: Binding(
                    get: { self.model.pendingDelete != nil },
                    set: { if $0 == false { self.model.pendingDelete = nil } }
                ),
                titleVisibility: .visible,
                presenting: self.model.pendingDelete
            ) { announcement in
                Button("feat.announcements.manage.delete.confirm.action", role: .destructive) {
                    Task { await self.model.delete(announcement) }
                }
                Button("common.cancel", role: .cancel) {}
            } message: { _ in
                Text("feat.announcements.manage.delete.confirm.message")
            }
            .alert(
                Text("feat.announcements.manage.delete.error.title"),
                isPresented: Binding(
                    get: { self.model.deleteFailure != nil },
                    set: { if $0 == false { self.model.deleteFailure = nil } }
                ),
                presenting: self.model.deleteFailure
            ) { failure in
                if failure.isRetryable {
                    Button("feat.courses.lecturer_composer.edit.retry") {
                        Task { await self.model.delete(failure.announcement) }
                    }
                    Button("common.cancel", role: .cancel) {}
                } else {
                    Button("common.ok", role: .cancel) {}
                }
            } message: { failure in
                Text(LocalizedStringKey(failure.messageKey))
            }
            .overlay {
                if self.model.isDeleting {
                    self.deletingOverlay
                }
            }
    }

    private var deletingOverlay: some View {
        ZStack {
            Color.black.opacity(0.2).ignoresSafeArea()
            VStack(spacing: Spacing.m) {
                ProgressView()
                    .controlSize(.large)
                    .tint(StudAppColor.brand)
                Text("feat.announcements.manage.deleting")
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(.primary)
            }
            .padding(Spacing.l)
            .studAppMaterialBackground(.thin, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("feat.announcements.manage.deleting"))
    }
}
