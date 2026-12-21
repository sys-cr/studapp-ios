//
//  GlobalAppearance.swift
//  StudIpUI
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Global UIKit appearance setup for the system NavigationBar (detail
//  pushes).
//
//  Tab root views use the custom nav bar via
//  View/studAppMainNavBar(title:) and hide the system navigation bar
//  there. Detail views (push navigation) keep the system nav bar –
//  this module gives it the app's look (opaque
//  `StudAppColor.background`, brand tint for buttons, subtle
//  separator line).
//

#if canImport(UIKit)

    import SwiftUI
    import UIKit

    /// Global UIKit appearance setup for the app.
    ///
    /// Called once in StudAppApp/init **before** the app's `body`
    /// renders. Sets the `appearance` proxy for `UINavigationBar`.
    ///
    /// **Threading:** UIKit appearance APIs require the main thread.
    /// Since `App.init` runs on the main thread, this is guaranteed –
    /// the `@MainActor` annotation is defensive.
    public enum StudAppGlobalAppearance {
        /// Applies the app's theme to UIKit's default appearance
        /// proxies. Idempotent – calling more than once is harmless but
        /// unnecessary.
        @MainActor
        public static func apply() {
            self.applyNavigationBarAppearance()
        }

        // MARK: - NavigationBar (detail views)

        /// System NavigationBar for **detail pushes** (tab root views
        /// hide the nav bar via StudAppMainNavBarModifier).
        /// Values:
        ///   - Background: `StudAppColor.background` (opaque).
        ///   - 0.5 pt separator (shadow).
        ///   - Title (inline + large): `StudAppFont.headline` equivalent
        ///     as a system font, foreground `label`.
        ///   - BarButtonItems / back-button tint: `StudAppColor.brand`.
        @MainActor
        private static func applyNavigationBarAppearance() {
            let appearance = UINavigationBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = UIColor(StudAppColor.background)
            appearance.shadowColor = UIColor(StudAppColor.backgroundTertiary)

            appearance.titleTextAttributes = [
                .foregroundColor: UIColor.label,
                .font: UIFont.systemFont(ofSize: 17, weight: .semibold)
            ]
            appearance.largeTitleTextAttributes = [
                .foregroundColor: UIColor.label,
                .font: UIFont.systemFont(ofSize: 28, weight: .bold)
            ]

            UINavigationBar.appearance().standardAppearance = appearance
            UINavigationBar.appearance().scrollEdgeAppearance = appearance
            UINavigationBar.appearance().compactAppearance = appearance
            UINavigationBar.appearance().compactScrollEdgeAppearance = appearance

            // Tint for back button + bar button items.
            UINavigationBar.appearance().tintColor = UIColor(StudAppColor.brand)
        }
    }

#endif
