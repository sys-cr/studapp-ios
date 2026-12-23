//
//  StudAppContent.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Single layout template for every top-level and push-detail view.
//  Composes `StudAppUnifiedNavBar` + an optional 44 pt SubBar slot +
//  a vertically-scrolling body on a neutral background, with footer
//  clearance for the custom tab bar baked in.
//
//  Why a wrapper:
//    - The footer clearance (`.contentMargins(.bottom, ...)`) is
//      applied centrally, so new push-detail views never forget it.
//    - The 64 pt header + 44 pt SubBar + body rhythm is the same for
//      every screen – one wrapper keeps it consistent.
//
//  Usage:
//    ```swift
//    StudAppContent(
//        title: "Termine",
//        trailing: { StudAppAvatarBubble(initials: "DS", a11yLabel: "Profil") { … } },
//        subBar: {
//            HStack {
//                StudAppSegmented(selection: $mode, options: […]) { … }
//                Spacer()
//                StudAppStepperButton(label: dateLabel, …)
//            }
//        }
//    ) {
//        // any scrolling body content (sections, lists, widget cards)
//    }
//    ```
//

import SwiftUI

/// Layout wrapper composing unified nav bar, optional SubBar, and a
/// scrolling body.
public struct StudAppContent<Leading: View, Trailing: View, SubBar: View, Content: View>: View {
    private let title: TextSource
    private let kind: StudAppNavBarKind
    private let leading: () -> Leading
    private let trailing: () -> Trailing
    private let subBar: () -> SubBar
    private let content: () -> Content

    /// Creates the layout with a title, optional nav bar slots and sub bar, and the scrolling content.
    /// Detail views leave out `title`; their bar shows only the back button.
    /// `kind` is `.sub` for the segments of a main view (a course's schedule,
    /// description …), `.main` otherwise.
    public init(
        title: LocalizedStringResource = "",
        kind: StudAppNavBarKind = .main,
        @ViewBuilder leading: @escaping () -> Leading = { EmptyView() },
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() },
        @ViewBuilder subBar: @escaping () -> SubBar = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(
            navTitle: .localized(title),
            kind: kind,
            leading: leading,
            trailing: trailing,
            subBar: subBar,
            content: content
        )
    }

    /// The layout with a title people wrote, shown as typed.
    public init(
        verbatimTitle: String,
        kind: StudAppNavBarKind = .main,
        @ViewBuilder leading: @escaping () -> Leading = { EmptyView() },
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() },
        @ViewBuilder subBar: @escaping () -> SubBar = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(
            navTitle: .verbatim(verbatimTitle),
            kind: kind,
            leading: leading,
            trailing: trailing,
            subBar: subBar,
            content: content
        )
    }

    private init(
        navTitle: TextSource,
        kind: StudAppNavBarKind,
        leading: @escaping () -> Leading,
        trailing: @escaping () -> Trailing,
        subBar: @escaping () -> SubBar,
        content: @escaping () -> Content
    ) {
        self.title = navTitle
        self.kind = kind
        self.leading = leading
        self.trailing = trailing
        self.subBar = subBar
        self.content = content
    }

    /// Nav bar, optional sub bar and the scrolling content.
    public var body: some View {
        VStack(spacing: 0) {
            if SubBar.self != EmptyView.self {
                self.subBarStrip
            }
            self.scrollBody
        }
        .background(StudAppColor.background.ignoresSafeArea())
        // Edge-swipe-back is attached centrally inside
        // `StudAppUnifiedNavBarModifier`, so every surface that
        // wears the unified nav bar – including those that wire
        // the modifier directly without going through this wrapper
        // (e.g. CourseSchedulePlanView) – inherits the gesture.
        .studAppUnifiedNavBar(
            navTitle: self.title,
            kind: self.kind,
            leading: self.leading,
            trailing: self.trailing
        )
    }

    private var subBarStrip: some View {
        VStack(spacing: 0) {
            self.subBar()
                .padding(.horizontal, Spacing.l)
                .padding(.top, Spacing.m)
                .padding(.bottom, Spacing.s + 2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
        }
    }

    private var scrollBody: some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                self.content()
            }
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.l)
            // Caps detail content to a readable width and centers it where
            // the column is wide (iPad, full-screen covers); a no-op on the
            // iPhone and inside the narrower iPad detail column.
            .readableContentWidth()
        }
        .scrollContentBackground(.hidden)
    }
}

#if DEBUG

    #Preview("Tab root – Übersicht") {
        StudAppContent(
            title: "Übersicht",
            trailing: {
                StudAppAvatarBubble(initials: "DS", a11yLabel: "Profil", action: {})
            }
        ) {
            ForEach(0 ..< 6, id: \.self) { idx in
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .frame(height: 120)
                    .overlay(Text(verbatim: "Widget \(idx + 1)"))
            }
        }
    }

    #Preview("Push detail – back + hero") {
        StudAppContent(
            title: "",
            leading: {
                StudAppBackButton(title: "Kurse", a11yLabel: "Zurück zu Kurse", action: {})
            }
        ) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(verbatim: "ANSS26.174")
                    .font(StudAppFont.lato(size: 13, weight: .semibold))
                    .foregroundStyle(StudAppColor.textSecondary)
                Text(verbatim: "American Studies")
                    .font(StudAppFont.lato(size: 24, weight: .bold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.ultraThinMaterial)
            )
        }
    }

#endif
