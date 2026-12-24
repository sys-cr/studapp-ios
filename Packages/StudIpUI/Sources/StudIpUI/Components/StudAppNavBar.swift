//
//  StudAppNavBar.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Entry point of the tab roots to the unified nav bar: the environment
//  configuration the shell fills (sidebar button, avatar, tab menu) and the
//  `studAppMainNavBar` modifier that reads it. The bar itself is
//  `StudAppUnifiedNavBar`.
//

import SwiftUI

// MARK: - Main-toolbar config via Environment

/// Configuration of the tab roots' top bar: an optional leading view (the
/// profile avatar on the overview) and the contextual action menu trailing.
/// Passed by MainTabView (app layer) via EnvironmentValues/studAppMainToolbar
/// to all root tabs and read by StudAppMainNavBarModifier.
@MainActor
public struct StudAppMainToolbarConfig {
    /// Stands before everything else in the bar, on tab roots and on pushed
    /// pages alike. The iPad shell puts the button here that reopens its
    /// collapsed sidebar; `nil` while there is none.
    public let sidebarButton: (@MainActor () -> AnyView)?
    /// Leading-slot content, `nil` for none.
    public let leading: (@MainActor () -> AnyView)?
    /// Trailing-slot menu content, `nil` for none. Returned as `AnyView` so
    /// each tab can supply structurally different menus from the same
    /// environment slot.
    public let trailingMenu: (@MainActor () -> AnyView)?

    /// Creates a configuration with optional leading content and trailing menu.
    public init(
        sidebarButton: (@MainActor () -> AnyView)? = nil,
        leading: (@MainActor () -> AnyView)? = nil,
        trailingMenu: (@MainActor () -> AnyView)? = nil
    ) {
        self.sidebarButton = sidebarButton
        self.leading = leading
        self.trailingMenu = trailingMenu
    }
}

private struct StudAppMainToolbarConfigKey: EnvironmentKey {
    static let defaultValue: StudAppMainToolbarConfig? = nil
}

public extension EnvironmentValues {
    /// Top-bar configuration injected by MainTabView. Root views read it
    /// indirectly via View/studAppMainNavBar(title:).
    var studAppMainToolbar: StudAppMainToolbarConfig? {
        get { self[StudAppMainToolbarConfigKey.self] }
        set { self[StudAppMainToolbarConfigKey.self] = newValue }
    }
}

// MARK: - Custom NavBar via safeAreaInset

/// ViewModifier that overlays the custom NavBar
/// via safeAreaInset(edge:spacing:content:) on top of the content view
/// and hides the system NavigationBar. Mandatory for every **tab-root
/// view** in the app; sub-detail views (push navigation) keep showing
/// the system bar with the back button.
///
/// Reads the home / avatar actions from
/// EnvironmentValues/studAppMainToolbar – the title comes as a modifier
/// argument because it differs per tab (Localizable key).
public struct StudAppMainNavBarModifier<Leading: View, Trailing: View>: ViewModifier {
    private let title: LocalizedStringResource
    private let leading: () -> Leading
    private let trailing: () -> Trailing

    /// Creates the modifier with a title and optional leading and trailing content.
    public init(
        title: LocalizedStringResource,
        @ViewBuilder leading: @escaping () -> Leading = { EmptyView() },
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.leading = leading
        self.trailing = trailing
    }

    /// Applies the unified nav bar with the explicit or configured leading and trailing content.
    public func body(content: Content) -> some View {
        // The unified bar fills the avatar and the tab menu from the
        // environment (see `StudAppUnifiedNavBarModifier`); views
        // presented modally pass their own leading slot – typically a
        // `StudAppBackButton` that calls the host's `dismiss()` – and a
        // `trailing:` builder (e.g. the announcements cover's own action
        // menu) that replaces the tab menu.
        content
            .background(StudAppColor.background.ignoresSafeArea())
            .studAppUnifiedNavBar(
                title: self.title,
                kind: .main,
                leading: self.leading,
                trailing: self.trailing
            )
    }
}

public extension View {
    /// Overlays the custom NavBar onto the
    /// content and hides the system NavigationBar.
    ///
    /// **Usage rule:** apply exactly once per **tab-root view** to the
    /// content in the NavigationStack. Sub-detail views pushed via
    /// `NavigationLink` / `navigationDestination` **must not** apply
    /// this modifier – they use the system NavBar with the back button.
    ///
    /// - Parameters:
    ///   - title: The view title as a Localizable key.
    ///   - leading: Optional leading-slot view builder – typically a
    ///     `StudAppBackButton` for modally-presented variants of the
    ///     view (sheet / fullScreenCover). Default is empty.
    ///   - trailing: Optional trailing-slot view builder. When set,
    ///     it overrides the env-driven `studAppMainToolbar.trailingMenu`
    ///     – modal hosts like the announcements cover use this to
    ///     mount their own per-cover action menu.
    func studAppMainNavBar(
        title: LocalizedStringResource,
        @ViewBuilder leading: @escaping () -> some View = { EmptyView() },
        @ViewBuilder trailing: @escaping () -> some View = { EmptyView() }
    ) -> some View {
        modifier(StudAppMainNavBarModifier(title: title, leading: leading, trailing: trailing))
    }
}
