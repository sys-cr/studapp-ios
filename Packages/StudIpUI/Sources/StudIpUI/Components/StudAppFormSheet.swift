//
//  StudAppFormSheet.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Unified chrome for action-menu-driven sheets (compose, add-widget,
//  pin-editor, …). Mirrors the visual contract the
//  ``MessageComposerView`` established so every sheet that the action
//  menu opens looks like a sibling instead of a stray system-Form.
//
//  Visual contract:
//    - `NavigationStack` host with `.navigationBarTitleDisplayMode(.inline)`.
//    - Aurora-wash background (brand color + soft gradient at the top)
//      replaces the gray system Form background.
//    - `.toolbarBackground(.regularMaterial, .visible)` on the nav bar
//      so the title sits on a subtle material strip.
//    - Leading "Cancel" / "Close" button (text comes from a
//      LocalizedStringKey so callers can pick `"common.cancel"` /
//      `"common.close"` per context).
//    - Optional trailing primary action (e.g. "Send", "Save").
//      When `primary == nil` the trailing slot stays empty –
//      read-only sheets simply close via the leading button.
//
//  Content is supplied via a `@ViewBuilder` closure; callers wrap
//  their `Form { … }` or `List { … }` inside.
//

import SwiftUI

/// Trailing primary action descriptor. `nil` ⇒ no trailing button.
///
/// `@unchecked Sendable`: `LocalizedStringKey` is an immutable SwiftUI value
/// that is not annotated `Sendable`, and the stored closure is already
/// main-actor isolated, so it can only ever run where it was formed.
public struct StudAppFormSheetPrimaryAction: @unchecked Sendable {
    /// Localized title of the trailing button.
    public let titleKey: LocalizedStringKey
    /// Whether the trailing button is enabled.
    public let isEnabled: Bool
    /// Action run when the trailing button is tapped.
    public let action: @MainActor () -> Void

    /// Creates a primary action descriptor.
    public init(
        titleKey: LocalizedStringKey,
        isEnabled: Bool = true,
        action: @escaping @MainActor () -> Void
    ) {
        self.titleKey = titleKey
        self.isEnabled = isEnabled
        self.action = action
    }
}

/// Sheet wrapper with the unified message-composer chrome.
public struct StudAppFormSheet<Content: View>: View {
    private let title: LocalizedStringKey
    private let cancelTitleKey: LocalizedStringKey
    private let onCancel: @MainActor () -> Void
    private let primary: StudAppFormSheetPrimaryAction?
    private let content: () -> Content

    /// Creates the sheet with a title, a cancel button, an optional primary action and the content.
    public init(
        title: LocalizedStringKey,
        cancelTitleKey: LocalizedStringKey = "common.cancel",
        onCancel: @escaping @MainActor () -> Void,
        primary: StudAppFormSheetPrimaryAction? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.cancelTitleKey = cancelTitleKey
        self.onCancel = onCancel
        self.primary = primary
        self.content = content
    }

    /// The content in a navigation stack with cancel and primary toolbar buttons.
    public var body: some View {
        NavigationStack {
            self.content()
                // The Form / List inside expects its content to sit
                // on the brand background rather than the system gray.
                // `.scrollContentBackground(.hidden)` reveals the
                // brand-color underlay set below.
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
                .navigationTitle(Text(self.title))
            // `navigationBarTitleDisplayMode` + `.navigationBar`
            // toolbarBackground are iOS-only. The macOS host has
            // no inline-title concept; without the guards the
            // SPM test target fails to compile against the
            // Linux/macOS sysroot.
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.regularMaterial, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
            #endif
                .toolbar { self.toolbarContent }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(self.cancelTitleKey) { self.onCancel() }
        }
        if let primary {
            ToolbarItem(placement: .confirmationAction) {
                Button(primary.titleKey) { primary.action() }
                    .disabled(!primary.isEnabled)
                    // Status not by color alone – `.disabled` already
                    // updates the VoiceOver trait; the opacity adds the
                    // visual cue without re-encoding the same signal
                    // twice.
                    .opacity(primary.isEnabled ? 1.0 : 0.5)
            }
        }
    }
}

#if DEBUG

    #Preview("Form sheet – primary action") {
        StudAppFormSheet(
            title: "Neue Nachricht",
            onCancel: {},
            primary: .init(titleKey: "Senden", isEnabled: false, action: {})
        ) {
            Form {
                Section("An") { Text("Name oder Benutzername") }
                Section("Betreff") { Text("Worum geht es?") }
                Section("Nachricht") { Text("…") }
            }
        }
    }

    #Preview("Form sheet – cancel-only") {
        StudAppFormSheet(
            title: "Widget hinzufügen",
            cancelTitleKey: "Fertig",
            onCancel: {}
        ) {
            List {
                Toggle("Termine", isOn: .constant(true))
                Toggle("Ankündigungen", isOn: .constant(true))
            }
        }
    }

#endif
