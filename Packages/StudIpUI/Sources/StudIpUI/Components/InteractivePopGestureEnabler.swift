//
//  InteractivePopGestureEnabler.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Restores the iOS edge-swipe-back gesture for push-detail views
//  whose system navigation bar is hidden (which `StudAppContent`
//  does via `.toolbar(.hidden, for: .navigationBar)`).
//
//  iOS 17's `NavigationStack` no longer guarantees a backing
//  `UINavigationController` in the view hierarchy – the previous
//  `UINavigationController` extension hack therefore stopped firing
//  on iOS 17 for the StudAppContent-wrapped detail views.
//
//  This pure-SwiftUI replacement adds a left-edge `DragGesture`
//  that pops the current view via the `@Environment(\.dismiss)`
//  action, matching what users expect from iOS Mail / Calendar.
//
//  Acceptance filter:
//    - `startLocation.x < 25`  → gesture must start within ~25 pt
//      of the page's own left edge (matches
//      UIScreenEdgePanGestureRecognizer's classic threshold). Measured
//      in the page, not on the screen: beside an open sidebar the page
//      starts further right.
//    - `translation.width > 100` AND predominantly horizontal
//      (`> 1.5x |Δy|`) → only fire when the user has clearly
//      committed to a back-swipe, not on accidental edge nudges.
//
//  Applied via `StudAppContent` once so every push-detail screen
//  that uses the wrapper inherits the gesture automatically.
//

import SwiftUI

/// SwiftUI replacement for the platform pop gesture, used on views
/// whose system navigation bar is hidden.
public struct InteractivePopBackSwipeModifier: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    /// `false` on the first page of a stack, where there is nothing to pop.
    @Environment(\.isPresented) private var isPresented

    /// Creates the modifier.
    public init() {}

    /// Adds a left-edge drag gesture that dismisses the view on a clear back-swipe.
    public func body(content: Content) -> some View {
        content
            .simultaneousGesture(
                DragGesture(minimumDistance: 20, coordinateSpace: .local)
                    .onEnded { value in
                        guard self.isPresented,
                              Self.isBackSwipe(startX: value.startLocation.x, translation: value.translation)
                        else { return }
                        self.dismiss()
                    }
            )
    }

    /// Whether a finished drag means "back".
    /// - Parameter startX: distance of the touch-down from the page's left edge.
    static func isBackSwipe(startX: CGFloat, translation: CGSize) -> Bool {
        startX < 25 && translation.width > 100 && translation.width > abs(translation.height) * 1.5
    }
}

public extension View {
    /// Adds a SwiftUI-native edge-swipe-back gesture that fires
    /// `dismiss()` on a left-edge swipe – used by push-detail
    /// surfaces whose system navigation bar is hidden so that the
    /// platform's own pop gesture would otherwise be disabled.
    func interactivePopBackSwipe() -> some View {
        modifier(InteractivePopBackSwipeModifier())
    }
}
