//
//  AnnouncementsRootView.swift
//  App / Features / Announcements
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Feature root for announcements.
//
//  Wires AnnouncementsViewModel to AnnouncementsView and owns the
//  NavigationStack for list -> detail. `navigationDestination` reacts
//  to a selected Announcement value and pushes AnnouncementDetailView.
//
//  Bulk read-state (mirrors the inbox pattern in `MessagesRootView`):
//    - Trailing action menu in the cover header carries the
//      "Select" toggle and a direct "Mark all as read"
//      entry.
//    - In edit mode, rows render a selection checkbox and toggle
//      their entry in `selectedIds` instead of opening the detail.
//    - The bottom `StudAppEditModeBar` runs the bulk-mark against the
//      current selection, falling back to "all unread visible" when
//      the selection is empty.
//

import StudIpCore
import StudIpUI
import SwiftUI

struct AnnouncementsRootView: View {
    @Bindable var viewModel: AnnouncementsViewModel

    /// Dismiss handle for the host `.fullScreenCover`.
    @Environment(\.dismiss) private var dismiss

    @State private var selectedAnnouncement: Announcement?
    @State private var editMode: Bool = false
    @State private var selectedIds: Set<String> = []
    /// Contextual help-sheet binding. The "Hilfe"-entry in the
    /// trailing action menu flips this; the sheet renders the
    /// announcements help topic.
    @State private var showsHelp: Bool = false

    var body: some View {
        NavigationStack {
            AnnouncementsView(
                state: self.viewModel.viewState,
                searchText: self.$viewModel.searchText,
                onSelect: { announcement in
                    self.selectedAnnouncement = announcement
                },
                onRetry: {
                    await self.viewModel.load()
                },
                courseTitles: self.viewModel.courseTitles,
                isRead: { self.viewModel.isRead($0) },
                onClose: { self.dismiss() },
                editMode: self.$editMode,
                selectedIds: self.$selectedIds,
                trailingMenu: { AnyView(self.trailingMenuContent) }
            )
            .navigationDestination(item: self.$selectedAnnouncement) { announcement in
                AnnouncementDetailView(
                    announcement: announcement,
                    onAppear: { self.viewModel.markAsRead(announcement) }
                )
            }
            .refreshable {
                await self.viewModel.load(force: true)
            }
            // Bottom edit-mode bar – same component the inbox uses.
            // Visible only while `editMode == true`. Primary action
            // marks the **selection** as read; when the selection is
            // empty we fall back to "all unread visible" so a single
            // tap in edit mode still lets the user clear the list.
            .safeAreaInset(edge: .bottom) {
                if self.editMode {
                    StudAppEditModeBar(
                        leadingTitle: "feat.announcements.bulk.done",
                        leadingIcon: "xmark",
                        leadingEnabled: true,
                        leadingAction: {
                            self.editMode = false
                            self.selectedIds.removeAll()
                        },
                        primaryTitle: self.selectedIds.isEmpty
                            ? "feat.announcements.bulk.mark_all_read"
                            : "feat.announcements.bulk.mark_selected_read",
                        primaryEnabled: self.viewModel.unreadVisibleCount > 0,
                        primaryAction: {
                            if self.selectedIds.isEmpty {
                                self.viewModel.bulkMarkAllUnreadInFilter()
                            } else {
                                self.viewModel.bulkMarkAsRead(ids: self.selectedIds)
                            }
                            self.selectedIds.removeAll()
                            self.editMode = false
                        }
                    )
                }
            }
        }
        .task { await self.viewModel.load() }
        .helpSheet(topic: .announcements, isPresented: self.$showsHelp)
    }

    /// Trailing action-menu inside the cover header. Two entries
    /// plus a divider – mirroring the inbox menu pattern so the
    /// two views feel like siblings.
    private var trailingMenuContent: some View {
        StudAppHeaderActionMenu(a11yLabel: "navbar.action_menu.a11y_label") {
            Button {
                if self.editMode {
                    self.selectedIds.removeAll()
                }
                self.editMode.toggle()
            } label: {
                Label(
                    self.editMode
                        ? "feat.announcements.menu.cancel_selection"
                        : "feat.announcements.menu.select",
                    systemImage: self.editMode ? "xmark.circle" : "checkmark.circle"
                )
            }
            Button {
                self.viewModel.bulkMarkAllUnreadInFilter()
            } label: {
                Label(
                    "feat.announcements.menu.mark_all_read",
                    systemImage: "envelope.open"
                )
            }
            .disabled(self.viewModel.unreadVisibleCount == 0)
            Divider()
            Button {
                self.showsHelp = true
            } label: {
                Label("help.menu.title", systemImage: "questionmark.circle")
            }
        }
    }
}

// MARK: - Previews

#if DEBUG

    #Preview("Loaded (preview)") {
        let vm = AnnouncementsViewModel(initialState: .loaded(Announcement.previewSet))
        AnnouncementsRootView(viewModel: vm)
    }

    #Preview("Loading") {
        let vm = AnnouncementsViewModel(initialState: .loading)
        AnnouncementsRootView(viewModel: vm)
    }

    #Preview("Error") {
        let vm = AnnouncementsViewModel(initialState: .error("feat.announcements.error.network"))
        AnnouncementsRootView(viewModel: vm)
    }

#endif
