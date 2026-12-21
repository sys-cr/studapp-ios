//
// BlubberComponents+Previews.swift
// StudIpUI / Components / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

#if DEBUG
    import SwiftUI

    #Preview("Kanal am Ungelesen-Trenner") {
        BlubberSampleScenes.channel()
    }

    #Preview("Kanal – Dunkel") {
        BlubberSampleScenes.channel()
            .preferredColorScheme(.dark)
    }

    #Preview("Kanal – Dynamic Type XXL") {
        BlubberSampleScenes.channel()
            .environment(\.dynamicTypeSize, .accessibility5)
    }

    #Preview("Sendezustände") {
        BlubberSampleScenes.sendStates()
    }

    #Preview("Sendezustände – Dunkel") {
        BlubberSampleScenes.sendStates()
            .preferredColorScheme(.dark)
    }

    #Preview("Konversationsliste") {
        BlubberSampleScenes.list()
    }

    #Preview("Konversationsliste – Dynamic Type XXL") {
        BlubberSampleScenes.list()
            .environment(\.dynamicTypeSize, .accessibility5)
    }

    #Preview("Lücke wird geladen") {
        BlubberSampleScenes.gapLoading()
    }

    #Preview("Leerer Kanal") {
        BlubberSampleScenes.empty()
    }
#endif
