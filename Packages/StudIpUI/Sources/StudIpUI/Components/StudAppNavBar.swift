//
//  StudAppNavBar.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Custom top bar for the app's main views.
//
//  Two variants:
//    - **`large`** – two-line: home button at top left (44x44 circle,
//      brand tint) + avatar bubble at top right (28x28, brand bg);
//      left-aligned 28 pt title below (Lato Bold, letter-spacing -0.6 pt).
//      Height ≈ 96 pt.
//    - **`compact`** – single-line: 44 pt min height, centered title.
//      Used in the file browser below the course level.
//
//  Constraints:
//     – Hit targets ≥ 44 pt for the home button; avatar 28 pt with
//                  surrounding 44 pt tap zone (`contentShape(Circle)` +
//                  padding covers it).
//      – works on 375 pt iPhone SE.
//       – avatar initials + tooltip + tap hint combined
//                  (not color alone).
//

import SwiftUI

/// Custom top bar for the app's main views.
///
/// Placed over the content view as `safeAreaInset(edge: .top)` – this
/// keeps the iOS NavigationBar slot free for custom layouts without
/// inheriting the default style.
public struct StudAppNavBar: View {
    /// Layout variant of the nav bar.
    public enum Style {
        /// Two-line with a left-aligned title (main views).
        case large
        /// Single-line with a centered title (sub-navigation, sheets).
        case compact
    }

    private let title: LocalizedStringKey
    private let style: Style
    private let leading: LeadingAction?
    private let trailing: TrailingSlot?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Configuration of the leading slot (home button).
    public struct LeadingAction {
        /// SF Symbol or Stud.IP asset name of the icon.
        public let icon: String // SF Symbol or StudIp custom
        /// Whether `icon` names an asset from the asset catalog.
        public let isStudIpAsset: Bool // whether from the asset catalog
        /// VoiceOver label of the button.
        public let a11yLabel: LocalizedStringKey
        /// Action run when the button is tapped.
        public let perform: () -> Void

        /// Creates a leading action from an icon, a VoiceOver label and an action.
        public init(
            icon: String,
            isStudIpAsset: Bool = false,
            a11yLabel: LocalizedStringKey,
            perform: @escaping () -> Void
        ) {
            self.icon = icon
            self.isStudIpAsset = isStudIpAsset
            self.a11yLabel = a11yLabel
            self.perform = perform
        }

        /// Default home button (opens the Home Cover).
        public static func home(perform: @escaping () -> Void) -> LeadingAction {
            LeadingAction(
                icon: "house",
                a11yLabel: "navbar.home.a11y_label",
                perform: perform
            )
        }

        /// Sidebar button (tab quick-access in the Home Cover).
        public static func sidebar(perform: @escaping () -> Void) -> LeadingAction {
            LeadingAction(
                icon: "sidebar.left",
                a11yLabel: "navbar.sidebar.a11y_label",
                perform: perform
            )
        }
    }

    /// Configuration of the trailing slot – typically an avatar bubble.
    public struct TrailingSlot {
        /// Initials shown in the avatar bubble.
        public let initials: String
        /// VoiceOver label of the avatar bubble.
        public let a11yLabel: LocalizedStringKey
        /// Action run when the avatar bubble is tapped.
        public let perform: () -> Void

        /// Creates a trailing slot from initials, a VoiceOver label and an action.
        public init(
            initials: String,
            a11yLabel: LocalizedStringKey,
            perform: @escaping () -> Void
        ) {
            // Cap at 2 characters max.
            let trimmed = String(initials.prefix(2)).uppercased()
            self.initials = trimmed.isEmpty ? "?" : trimmed
            self.a11yLabel = a11yLabel
            self.perform = perform
        }
    }

    /// Creates a nav bar with a title, a style and optional leading and trailing slots.
    public init(
        title: LocalizedStringKey,
        style: Style = .large,
        leading: LeadingAction? = nil,
        trailing: TrailingSlot? = nil
    ) {
        self.title = title
        self.style = style
        self.leading = leading
        self.trailing = trailing
    }

    /// The bar laid out for the selected style.
    public var body: some View {
        Group {
            switch self.style {
            case .large: self.largeBody
            case .compact: self.compactBody
            }
        }
        .background(StudAppColor.background.ignoresSafeArea(edges: .top))
    }

    // MARK: - Large

    private var largeBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top row: leading + spacer + trailing (44 pt min-height)
            HStack(spacing: Spacing.s) {
                if let leading {
                    self.leadingButton(leading)
                } else {
                    Spacer().frame(width: HitTarget.minimum, height: HitTarget.minimum)
                }

                Spacer()

                if let trailing {
                    self.trailingAvatar(trailing)
                }
            }
            .frame(minHeight: HitTarget.minimum)
            .padding(.horizontal, Spacing.l)
            .padding(.top, Spacing.s)

            // Title line: left-aligned, 28 pt Lato Bold
            Text(self.title)
                .font(StudAppFont.title)
                .fontWeight(.bold)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Spacing.l)
                .padding(.top, Spacing.xs)
                .padding(.bottom, Spacing.m)
        }
    }

    // MARK: - Compact

    private var compactBody: some View {
        ZStack {
            // Centered title
            Text(self.title)
                .font(StudAppFont.headline)
                .foregroundStyle(.primary)
                // Wraps instead of breaking mid-word once the type size
                // outgrows the bar.
                .lineLimit(self.dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            HStack {
                if let leading {
                    self.leadingButton(leading)
                } else {
                    Spacer().frame(width: HitTarget.minimum, height: HitTarget.minimum)
                }

                Spacer()

                if let trailing {
                    self.trailingAvatar(trailing)
                } else {
                    Spacer().frame(width: HitTarget.minimum, height: HitTarget.minimum)
                }
            }
        }
        .frame(minHeight: HitTarget.minimum)
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 0.5)
        }
    }

    // MARK: - Sub-views

    private func leadingButton(_ action: LeadingAction) -> some View {
        Button {
            action.perform()
        } label: {
            self.iconView(for: action)
                .imageScale(.medium)
                // Brand-soft tile instead of brand at 10%: identical in light
                // mode, but in dark mode it keeps contrast against the
                // anthracite background instead of fading to an almost
                // invisible 10% indigo. Consistent with the empty-state +
                // WidgetCard icon pattern.
                .frame(width: HitTarget.minimum, height: HitTarget.minimum)
                .background(StudAppColor.accentSoft, in: Circle())
                .foregroundStyle(StudAppColor.brand)
        }
        .accessibilityLabel(Text(action.a11yLabel))
    }

    @ViewBuilder
    private func iconView(for action: LeadingAction) -> some View {
        if action.isStudIpAsset {
            // Stud.IP custom SVG from the asset catalog.
            // Falls back to an SF Symbol if the asset does not yet exist.
            Image(action.icon, bundle: .module)
                .renderingMode(.template)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 22, height: 22)
        } else {
            Image(systemName: action.icon)
                .studAppSymbolFont(size: 18, weight: .medium, relativeTo: .body)
        }
    }

    private func trailingAvatar(_ slot: TrailingSlot) -> some View {
        Button {
            slot.perform()
        } label: {
            Text(verbatim: slot.initials)
                .font(StudAppFont.lato(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                // Aurora brand mark – as in HomeCoverView. Gives every top bar a
                // prominent brand anchor; white initials stay readable
                // thanks to the saturated (indigo) gradient center.
                .background(
                    Circle().fill(StudAppGradient.band)
                )
                .contentShape(Circle())
                .frame(width: HitTarget.minimum, height: HitTarget.minimum)
        }
        .accessibilityLabel(Text(slot.a11yLabel))
    }
}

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

// MARK: - Previews

#if DEBUG

    #Preview("Large – Termine") {
        VStack(spacing: 0) {
            StudAppNavBar(
                title: "Termine",
                style: .large,
                leading: .home(perform: {}),
                trailing: .init(initials: "MM", a11yLabel: "Profil", perform: {})
            )
            Spacer()
        }
    }

    #Preview("Large – Dark") {
        VStack(spacing: 0) {
            StudAppNavBar(
                title: "Dateien",
                style: .large,
                leading: .home(perform: {}),
                trailing: .init(initials: "BS", a11yLabel: "Profil", perform: {})
            )
            Spacer()
        }
        .preferredColorScheme(.dark)
    }

    #Preview("Compact – Material") {
        VStack(spacing: 0) {
            StudAppNavBar(
                title: "Material",
                style: .compact,
                leading: .home(perform: {})
            )
            Spacer()
        }
    }

    #Preview("Large – Home-Cover (sidebar)") {
        VStack(spacing: 0) {
            StudAppNavBar(
                title: "Übersicht",
                style: .large,
                leading: .sidebar(perform: {}),
                trailing: .init(initials: "MM", a11yLabel: "Profil", perform: {})
            )
            Spacer()
        }
    }

#endif
