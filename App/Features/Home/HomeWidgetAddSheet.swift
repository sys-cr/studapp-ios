// HomeWidgetAddSheet.swift
// App / Features / Home
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Widget-add sheet for the home tab's customisation flow. Caller
// presents it from the action menu ("Add widget"). It is a
// plain list backed by `HomeLayoutRepository`.

import StudIpPlatform
import StudIpUI
import SwiftUI

/// Sheet that lets the user toggle home widgets on/off + reset to
/// the role-default layout. Backed by `HomeLayoutRepository`.
struct HomeWidgetAddSheet: View {
    let onDismiss: () -> Void
    /// Whether the institution offers Blubber; hides the chat toggle otherwise.
    var isBlubberAvailable: Bool = false
    /// Whether the institution offers a mensa (registry feature `mensa` and a
    /// usable `links.mensa`); hides the mensa toggle otherwise.
    var isMensaAvailable: Bool = false
    /// Called after the chat widget was switched off: deletes the local chat data.
    var onBlubberRemoved: (() -> Void)?

    @State private var confirmingBlubberRemoval = false
    @State private var visibleSlots: Set<HomeWidgetSlot> = HomeLayoutRepository.shared.visibleSlots()

    var body: some View {
        StudAppFormSheet(
            title: "feat.home.widget_add.title",
            cancelTitleKey: "feat.home.widget_add.done",
            onCancel: { self.onDismiss() }
        ) {
            Form {
                Section {
                    // Filter to the user-toggleable subset – the unwired
                    // profile slot stays out. See `isUserToggleable`.
                    ForEach(self.offeredSlots, id: \.self) { slot in
                        Toggle(
                            isOn: Binding(
                                get: { self.visibleSlots.contains(slot) },
                                set: { newValue in
                                    if slot == .blubber, newValue == false {
                                        self.confirmingBlubberRemoval = true
                                        return
                                    }
                                    self.setVisible(slot, newValue)
                                }
                            )
                        ) {
                            Label(slot.titleKey, systemImage: slot.systemImageName)
                        }
                    }
                } header: {
                    Text("feat.home.widget_add.section.header")
                        .foregroundStyle(StudAppColor.textSecondary)
                }

                Section {
                    Button(role: .destructive) {
                        let defaults = HomeLayoutRepository.shared.resetToDefault()
                        self.visibleSlots = defaults
                    } label: {
                        Label("feat.home.widget_add.reset", systemImage: "arrow.uturn.backward")
                            .foregroundStyle(StudAppColor.dangerOnSurface)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .confirmationDialog(
            "feat.home.widget_add.blubber.remove.title",
            isPresented: self.$confirmingBlubberRemoval,
            titleVisibility: .visible,
            actions: {
                Button("feat.home.widget_add.blubber.remove.confirm", role: .destructive) {
                    self.setVisible(.blubber, false)
                    self.onBlubberRemoved?()
                }
                Button("common.cancel", role: .cancel) {}
            },
            message: { Text("feat.home.widget_add.blubber.remove.message") }
        )
    }

    private var offeredSlots: [HomeWidgetSlot] {
        Self.offeredSlots(isBlubberAvailable: self.isBlubberAvailable, isMensaAvailable: self.isMensaAvailable)
    }

    /// The tiles the catalogue lists: the user-toggleable ones, without the
    /// chat and the mensa when the institution does not offer them. A stored
    /// "on" for a tile left out stays harmless – the tile renders nothing.
    static func offeredSlots(isBlubberAvailable: Bool, isMensaAvailable: Bool) -> [HomeWidgetSlot] {
        HomeWidgetSlot.allCases.filter { slot in
            slot.isUserToggleable
                && (slot != .blubber || isBlubberAvailable)
                && (slot != .mensa || isMensaAvailable)
        }
    }

    private func setVisible(_ slot: HomeWidgetSlot, _ visible: Bool) {
        if visible {
            self.visibleSlots.insert(slot)
        } else {
            self.visibleSlots.remove(slot)
        }
        HomeLayoutRepository.shared.setVisibleSlots(self.visibleSlots)
    }
}
