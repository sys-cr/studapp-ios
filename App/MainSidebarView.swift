//
//  MainSidebarView.swift
//  App
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Sidebar of the regular-width shell (iPad, unfolded iPhone Duo). Lists
//  the five primary sections and drives ``MainTabView``'s `selectedTab`.
//  The profile avatar and the per-section action menu stay in each
//  section's own top bar beside it, so the sidebar carries only
//  the section list and no toolbar of its own.
//

import StudIpUI
import SwiftUI

/// Section list in the sidebar of ``MainTabView`` on regular width.
/// Selecting a row sets ``MainTabView``'s `selectedTab`.
///
/// The rows are buttons rather than a `List` selection: the split view ties
/// a list selection to its detail column, which stays empty here.
struct MainSidebarView: View {
    /// Currently selected section, owned by ``MainTabView``.
    @Binding var selection: AppTab
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        List {
            ForEach(AppTab.allCases, id: \.self) { tab in
                Button {
                    self.selection = tab
                } label: {
                    tab.sidebarLabel(
                        accessibilitySize: self.dynamicTypeSize.isAccessibilitySize,
                        isSelected: tab == self.selection
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverEffect()
                .foregroundStyle(tab == self.selection ? StudAppColor.accentOnSoft : Color.primary)
                .fontWeight(tab == self.selection ? .semibold : .regular)
                .listRowBackground(
                    RoundedRectangle(cornerRadius: Radius.card)
                        .fill(tab == self.selection ? StudAppColor.accentSoft : Color.clear)
                )
                .accessibilityAddTraits(tab == self.selection ? .isSelected : [])
                .accessibilityIdentifier("shell.sidebar.\(tab.rawValue)")
            }
        }
        .listStyle(.sidebar)
        .navigationTitle(Text(verbatim: "Stud.App"))
        .toolbarBackground(.hidden, for: .navigationBar)
    }
}

/// Header button that opens the collapsed sidebar again.
struct MainSidebarButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            Image(systemName: "sidebar.leading")
                .studAppSymbolFont(size: 20, weight: .regular, relativeTo: .body)
                .foregroundStyle(.primary)
                .frame(minWidth: HitTarget.minimum, minHeight: HitTarget.minimum)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityLabel("navbar.sidebar.show.a11y")
        .accessibilityIdentifier("shell.sidebar.show")
    }
}

#if DEBUG

    #Preview("Sidebar") {
        @Previewable @State var selection: AppTab = .home
        NavigationSplitView {
            MainSidebarView(selection: $selection)
        } detail: {
            Text(verbatim: "Detail")
        }
    }

#endif
