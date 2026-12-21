//
//  MensaCard+Previews.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Preview states for MensaCard: loaded / closed / no-plan / loading / error,
//  plus dark + accessibility text size. Doubles as snapshot-test references.
//

#if DEBUG

    import StudIpCore
    import SwiftUI

    private extension MensaCard.Content {
        static let sample = MensaCard.Content.menu(MockMensaDataProvider.sampleOpen().meals)
    }

    private func framed(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(title).font(StudAppFont.headline)
            content()
                .padding(Spacing.l)
                .background(
                    StudAppColor.background,
                    in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                )
        }
        .padding()
    }

    #Preview("Loaded") {
        framed("Hauptmensa") { MensaCard(.sample) }
    }

    #Preview("Closed / no plan") {
        VStack(spacing: Spacing.l) {
            framed("Geschlossen") { MensaCard(.closed) }
            framed("Kein Plan") { MensaCard(.noPlan) }
        }
    }

    #Preview("Loading / error") {
        VStack(spacing: Spacing.l) {
            framed("Lädt") { MensaCard(.loading) }
            framed("Fehler") { MensaCard(.error, onRetry: {}) }
        }
    }

    #Preview("Dark") {
        framed("Hauptmensa") { MensaCard(.sample) }
            .preferredColorScheme(.dark)
    }

    #Preview("Dynamic Type XXL") {
        framed("Hauptmensa") { MensaCard(.sample) }
            .environment(\.dynamicTypeSize, .accessibility5)
    }

#endif
