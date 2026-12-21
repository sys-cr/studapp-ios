//
//  StudAppUnifiedNavBar.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Single header recipe for every top-level and push-detail view in
//  the app. ~64 pt, single-line, centred title on the plain page
//  background – no coloured strip, no dividing line.
//
//  Title weight tells the level: a main view (tab root, list, settings
//  page) wears a bold title, a sub-view (a segment of a course, a
//  detail) the regular weight – see `StudAppNavBarKind`. The back
//  button always carries the name of the screen it returns to.
//
//  Slot semantics:
//    - **leading**: app-side decides – brand logo on Home, back button
//      on push-detail, empty everywhere else.
//    - **trailing**: avatar bubble on tab roots, contextual actions
//      (Compose / Share / Done) on push-detail.
//
//  Generic Leading / Trailing parameters keep the API type-safe
//  without forcing every caller through `AnyView`. The two off-the-
//  shelf slot views – `StudAppBackButton` and `StudAppAvatarBubble`
//  – cover the typical cases and share the foreground-style policy
//  (`.primary`).
//

import SwiftUI

/// Level of the screen a header belongs to. It only changes the weight
/// of the centred title.
public enum StudAppNavBarKind: Sendable {
    /// A main view – tab root, list or settings page. Bold title.
    case main
    /// A sub-view of a main view, e.g. a segment of a course. Regular title.
    case sub
}

/// Unified 64 pt header bar on the page background. Attach via the
/// `studAppUnifiedNavBar` view modifier so the bar slots into the
/// safe-area inset and hides the system navigation bar.
public struct StudAppUnifiedNavBar<Leading: View, Trailing: View>: View {
    private let title: Text
    private let kind: StudAppNavBarKind
    private let leading: () -> Leading
    private let trailing: () -> Trailing

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Creates the bar with a title and optional leading and trailing content.
    public init(
        title: LocalizedStringKey,
        kind: StudAppNavBarKind = .main,
        @ViewBuilder leading: @escaping () -> Leading = { EmptyView() },
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.init(title: Text(title), kind: kind, leading: leading, trailing: trailing)
    }

    /// Creates the bar with a ready-made title. Text people wrote goes in as
    /// `Text(verbatim:)`: a localized key would read Markdown and links in it.
    public init(
        title: Text,
        kind: StudAppNavBarKind = .main,
        @ViewBuilder leading: @escaping () -> Leading = { EmptyView() },
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.kind = kind
        self.leading = leading
        self.trailing = trailing
    }

    /// Leading content, centred title and trailing content in one row.
    ///
    /// The title keeps its natural width on the screen's centre line; the
    /// two slots share what is left of the bar in equal parts, so a long
    /// back label shortens rather than pushing the title off centre.
    public var body: some View {
        HStack(spacing: Spacing.s) {
            self.slot(alignment: .leading) { self.leading() }
            self.title
                .font(self.kind == .main ? StudAppFont.title3 : StudAppFont.lato(size: 20))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
                // One line beside the slots; only at accessibility sizes,
                // where everything is large, does the title take a second.
                .lineLimit(self.dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
                .accessibilityAddTraits(.isHeader)
            self.slot(alignment: .trailing) { self.trailing() }
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s)
        .frame(minHeight: 64)
        .background(StudAppColor.background.ignoresSafeArea(edges: .top))
    }

    /// A side slot that takes its share of the width even when empty, so the
    /// title stays on the centre line.
    private func slot(alignment: Alignment, @ViewBuilder content: () -> some View) -> some View {
        ZStack(alignment: alignment) {
            Color.clear.frame(height: 1)
            content()
        }
        .frame(maxWidth: .infinity, alignment: alignment)
    }
}

// MARK: - Modifier – attaches the bar to a view via safeAreaInset

/// ViewModifier that overlays the unified nav bar at the top safe-
/// area inset and hides the system navigation bar (iOS / visionOS /
/// macCatalyst). Use this on every tab-root view *and* on push-detail
/// destinations.
public struct StudAppUnifiedNavBarModifier<Leading: View, Trailing: View>: ViewModifier {
    @Environment(\.studAppMainToolbar) private var config
    private let title: Text
    private let kind: StudAppNavBarKind
    private let leading: () -> Leading
    private let trailing: () -> Trailing

    /// Creates the modifier with a title and leading and trailing content.
    public init(
        title: Text,
        kind: StudAppNavBarKind = .main,
        @ViewBuilder leading: @escaping () -> Leading,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.title = title
        self.kind = kind
        self.leading = leading
        self.trailing = trailing
    }

    /// Places the unified nav bar in the top safe-area inset and hides the system navigation bar.
    public func body(content: Content) -> some View {
        // Every header carries the profile avatar and the tab's action
        // menu from the environment. Where the page brings its own leading
        // content (a back button), the avatar moves to the trailing side so
        // both stay reachable; a page-supplied trailing view replaces the
        // menu.
        let hasOwnLeading = Leading.self != EmptyView.self
        let hasOwnTrailing = Trailing.self != EmptyView.self
        let config = self.config
        let leading = self.leading
        let trailing = self.trailing
        let bar = StudAppUnifiedNavBar(
            title: self.title,
            kind: self.kind,
            leading: {
                HStack(spacing: Spacing.s) {
                    if let sidebarButton = config?.sidebarButton {
                        sidebarButton()
                    }
                    if hasOwnLeading {
                        leading()
                    } else if let avatar = config?.leading {
                        avatar()
                    }
                }
            },
            trailing: {
                HStack(spacing: Spacing.xs) {
                    if hasOwnLeading, let avatar = config?.leading {
                        avatar()
                    }
                    if hasOwnTrailing {
                        trailing()
                    } else if let menu = config?.trailingMenu {
                        menu()
                    }
                }
            }
        )

        // The swipe-back gesture is attached here (and not on each
        // call site) so every surface that wears the unified nav bar
        // – push-detail or tab-root – inherits the iOS edge-swipe
        // pop affordance. On a tab root there is nothing to pop and
        // the modifier's `dismiss()` is a no-op, so the gesture
        // costs nothing where it does not apply.
        #if os(iOS) || os(tvOS) || os(visionOS) || targetEnvironment(macCatalyst)
            return content
                .toolbar(.hidden, for: .navigationBar)
                .safeAreaInset(edge: .top, spacing: 0) { bar.clearOfWindowControls() }
                .interactivePopBackSwipe()
        #else
            return content
                .safeAreaInset(edge: .top, spacing: 0) { bar }
        #endif
    }
}

private extension View {
    /// Moves the bar's content past the close, minimise and full-screen
    /// buttons an iPad window carries in its corner. No effect in full
    /// screen, on the iPhone and before iOS 26, which have none.
    @ViewBuilder
    func clearOfWindowControls() -> some View {
        #if os(iOS)
            if #available(iOS 26.0, *) {
                self.containerCornerOffset(.leading, sizeToFit: true)
                    .background(StudAppColor.background.ignoresSafeArea(edges: .top))
            } else {
                self
            }
        #else
            self
        #endif
    }
}

public extension View {
    /// Overlays a unified 64 pt nav bar. Leading and
    /// trailing slots are open: pass `StudAppBackButton` /
    /// `StudAppAvatarBubble` (built-in helpers) or any custom view.
    func studAppUnifiedNavBar(
        title: LocalizedStringKey,
        kind: StudAppNavBarKind = .main,
        @ViewBuilder leading: @escaping () -> some View = { EmptyView() },
        @ViewBuilder trailing: @escaping () -> some View = { EmptyView() }
    ) -> some View {
        self.studAppUnifiedNavBar(title: Text(title), kind: kind, leading: leading, trailing: trailing)
    }

    /// ``studAppUnifiedNavBar(title:kind:leading:trailing:)`` with a
    /// ready-made title, for text people wrote (`Text(verbatim:)`).
    func studAppUnifiedNavBar(
        title: Text,
        kind: StudAppNavBarKind = .main,
        @ViewBuilder leading: @escaping () -> some View = { EmptyView() },
        @ViewBuilder trailing: @escaping () -> some View = { EmptyView() }
    ) -> some View {
        modifier(
            StudAppUnifiedNavBarModifier(
                title: title,
                kind: kind,
                leading: leading,
                trailing: trailing
            )
        )
    }
}

// MARK: - Pushed pages

/// Header for a page pushed onto a `NavigationStack`: the labelled back
/// button pops the page.
private struct StudAppPushedNavBarModifier<Trailing: View>: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    let title: Text
    let kind: StudAppNavBarKind
    let backTitle: LocalizedStringKey
    let trailing: () -> Trailing

    func body(content: Content) -> some View {
        content.studAppUnifiedNavBar(
            title: self.title,
            kind: self.kind,
            leading: {
                StudAppBackButton(title: self.backTitle, a11yLabel: self.backTitle) {
                    self.dismiss()
                }
            },
            trailing: self.trailing
        )
    }
}

public extension View {
    /// The unified header for a page pushed onto a navigation stack, with
    /// the back button labelled `backTitle` – the name of the screen it
    /// returns to. Use instead of `navigationTitle` so every page wears the
    /// same header.
    func studAppPushedNavBar(
        title: LocalizedStringKey,
        kind: StudAppNavBarKind = .sub,
        backTitle: LocalizedStringKey,
        @ViewBuilder trailing: @escaping () -> some View = { EmptyView() }
    ) -> some View {
        self.studAppPushedNavBar(title: Text(title), kind: kind, backTitle: backTitle, trailing: trailing)
    }

    /// ``studAppPushedNavBar(title:kind:backTitle:trailing:)`` with a
    /// ready-made title, for text people wrote (`Text(verbatim:)`).
    func studAppPushedNavBar(
        title: Text,
        kind: StudAppNavBarKind = .sub,
        backTitle: LocalizedStringKey,
        @ViewBuilder trailing: @escaping () -> some View = { EmptyView() }
    ) -> some View {
        modifier(StudAppPushedNavBarModifier(
            title: title,
            kind: kind,
            backTitle: backTitle,
            trailing: trailing
        ))
    }
}

#if DEBUG

    #Preview("Tab root – avatar only") {
        Color(StudAppColor.background)
            .studAppUnifiedNavBar(
                title: "Termine",
                trailing: {
                    StudAppAvatarBubble(
                        initials: "DS",
                        a11yLabel: "Profil",
                        action: {}
                    )
                }
            )
    }

    #Preview("Push detail – back + nothing") {
        Color(StudAppColor.background)
            .studAppUnifiedNavBar(
                title: "",
                leading: {
                    StudAppBackButton(
                        title: "Kurse",
                        a11yLabel: "Zurück zu Kurse",
                        action: {}
                    )
                }
            )
    }

    #Preview("Tab root – Dark") {
        Color(StudAppColor.background)
            .studAppUnifiedNavBar(
                title: "Kurse",
                trailing: {
                    StudAppAvatarBubble(
                        initials: "DS",
                        a11yLabel: "Profil",
                        action: {}
                    )
                }
            )
            .preferredColorScheme(.dark)
    }

#endif
