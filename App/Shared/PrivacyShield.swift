//
//  PrivacyShield.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The cover shown in the app-switcher snapshot. A SwiftUI overlay sits
//  below every presented sheet, so an open composer, message or file
//  preview would still show in the snapshot; the cover therefore lives in
//  a window of its own above sheets and alerts.
//

import StudIpUI
import SwiftUI
import UIKit

@MainActor
final class PrivacyShield {
    /// Above sheets (they live in the app window) and system alerts.
    static let windowLevel = UIWindow.Level.alert + 1

    private(set) var window: UIWindow?

    /// Creates the (hidden) cover window once the scene is known, so
    /// showing it later is only a flag flip – between `.inactive` and the
    /// snapshot there are just a few milliseconds.
    func attach(to scene: UIWindowScene) {
        guard self.window?.windowScene !== scene else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = Self.windowLevel
        let host = UIHostingController(rootView: PrivacySnapshotCover())
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.isHidden = true
        // Hidden from VoiceOver; the scene is
        // inactive whenever the cover shows.
        window.accessibilityElementsHidden = true
        self.window = window
    }

    func setVisible(_ visible: Bool) {
        self.window?.isHidden = visible == false
    }
}

extension View {
    /// Covers the whole scene, sheets included, while `isActive`.
    func privacyShield(isActive: Bool) -> some View {
        self.modifier(PrivacyShieldModifier(isActive: isActive))
    }
}

private struct PrivacyShieldModifier: ViewModifier {
    let isActive: Bool
    @State private var shield = PrivacyShield()

    func body(content: Content) -> some View {
        content
            .background(WindowSceneReader { scene in
                self.shield.attach(to: scene)
                self.shield.setVisible(self.isActive)
            })
            .onChange(of: self.isActive) { _, active in
                self.shield.setVisible(active)
            }
    }
}

/// Hands the hosting window's scene to `onScene` once the view is in a
/// window.
private struct WindowSceneReader: UIViewRepresentable {
    let onScene: (UIWindowScene) -> Void

    func makeUIView(context: Context) -> SceneProbeView {
        let view = SceneProbeView()
        view.onScene = self.onScene
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: SceneProbeView, context: Context) {}

    final class SceneProbeView: UIView {
        var onScene: ((UIWindowScene) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let scene = self.window?.windowScene { self.onScene?(scene) }
        }
    }
}

/// Brand-colour cover with a lock symbol, rendered in the app-switcher
/// snapshot instead of the real content.
struct PrivacySnapshotCover: View {
    var body: some View {
        ZStack {
            StudAppColor.brand
                .ignoresSafeArea()
            StudAppGradient.band
                .opacity(0.50)
                .blur(radius: 80)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            VStack(spacing: Spacing.m) {
                Image(systemName: "lock.fill")
                    .studAppSymbolFont(size: 56, weight: .regular, relativeTo: .largeTitle)
                    .foregroundStyle(.white.opacity(0.85))
                    .accessibilityHidden(true)
                Text("privacy.snapshot.placeholder")
                    .font(StudAppFont.title3.weight(.semibold))
                    .foregroundStyle(.white)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
