//
// StudAppAuroraRim.swift
// StudIpUI / Components
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// The thin rim in the scheme's band that frames blocks and tiles. It
// replaces heavier chrome (glows, marks before headings): the surface
// stays calm and the brand shows at the edge. With increased contrast the
// rim becomes a solid line.
//

import SwiftUI

public extension View {
    /// Card surface with a thin rim in the scheme's band.
    ///
    /// - Parameters:
    ///   - strong: A fuller rim for the one block that leads a screen.
    ///   - cornerRadius: Corner radius of the surface.
    func studAppAuroraRim(strong: Bool = false, cornerRadius: CGFloat = Radius.card) -> some View {
        self.modifier(AuroraRim(cornerRadius: cornerRadius, strong: strong))
    }
}

private struct AuroraRim: ViewModifier {
    let cornerRadius: CGFloat
    let strong: Bool
    @Environment(\.studAppEffectiveContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: self.cornerRadius, style: .continuous)
        content
            .background(StudAppColor.backgroundSecondary, in: shape)
            .overlay {
                if self.contrast == .increased {
                    shape.strokeBorder(Color.primary.opacity(0.6), lineWidth: 1.5)
                } else {
                    shape.strokeBorder(StudAppGradient.band, lineWidth: self.strong ? 1.5 : 1)
                        .opacity(self.strong ? 1 : 0.55)
                }
            }
    }
}
