//
//  StudAppMaterialBackground.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Single source of truth for translucent surface backgrounds. Renders
//  the requested SwiftUI `Material` normally, but swaps to an opaque
//  theme fill when the user enables "Reduce Transparency" or reads at an
//  accessibility text size. Translucent
//  blur over arbitrary content has an undefined contrast situation, so
//  the opaque fallback keeps surfaces readable. WCAG 2.2 AA /
//  accessibility-first.
//

import SwiftUI

/// The translucent material level a surface uses by default.
public enum StudAppSurfaceMaterial: Sendable {
    case ultraThin
    case thin
    case regular

    var material: Material {
        switch self {
        case .ultraThin: .ultraThinMaterial
        case .thin: .thinMaterial
        case .regular: .regularMaterial
        }
    }
}

public extension View {
    /// Fills the receiver's background with a translucent material, or an
    /// opaque theme fill when Reduce Transparency is on.
    ///
    /// - Parameters:
    ///   - material: The translucent level to use when transparency is allowed.
    ///   - shape: The shape to clip the fill to. Defaults to a plain rectangle.
    ///   - opaqueFill: The opaque color used when Reduce Transparency is on.
    func studAppMaterialBackground(
        _ material: StudAppSurfaceMaterial = .ultraThin,
        in shape: some Shape = Rectangle(),
        opaqueFill: Color = StudAppColor.backgroundSecondary
    ) -> some View {
        modifier(StudAppMaterialBackgroundModifier(
            material: material,
            shape: AnyShape(shape),
            opaqueFill: opaqueFill
        ))
    }
}

private struct StudAppMaterialBackgroundModifier: ViewModifier {
    let material: StudAppSurfaceMaterial
    let shape: AnyShape
    let opaqueFill: Color

    @Environment(\.studAppPrefersOpaqueSurfaces) private var reduceTransparency
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        content.background {
            // At accessibility text sizes content reaches under these bars
            // far more often, and text read through a blur has no defined
            // contrast – so the opaque fill applies there as well.
            if self.reduceTransparency || self.dynamicTypeSize.isAccessibilitySize {
                self.shape.fill(self.opaqueFill)
            } else {
                self.shape.fill(self.material.material)
            }
        }
    }
}
