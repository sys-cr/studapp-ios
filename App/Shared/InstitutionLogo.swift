//
//  InstitutionLogo.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The institution's logo from its discovery (`branding.logoUrl`), where it
//  identifies the institution: the connect confirmation and the account
//  row of the settings. The picture loads through the remote image loader
//  and only from the instance's own host; until it is there, and when it
//  cannot be loaded (another host, a format the system cannot decode such
//  as SVG, no network), the generic institution symbol stands.
//

import StudIpCore
import StudIpPlatform
import SwiftUI

/// Where an institution's logo may come from.
struct InstitutionLogoSource: Equatable {
    let url: URL
    /// The instance's host – the only one the logo is loaded from.
    let allowedHost: String

    /// `nil` when the institution names no logo or its host is unknown.
    init?(organization: Organization) {
        guard let url = organization.logoUrl, let host = organization.jsonApiBaseUrl.host, host.isEmpty == false
        else { return nil }
        self.url = url
        self.allowedHost = host
    }
}

/// The logo in a square of `size` points, the institution symbol otherwise.
struct InstitutionLogo: View {
    let source: InstitutionLogoSource?
    let loader: RemoteImageLoader?
    var size: CGFloat = 22

    @Environment(\.displayScale) private var displayScale
    @State private var image: Image?

    var body: some View {
        Group {
            if let image {
                image
                    .resizable()
                    .scaledToFit()
                    .frame(width: self.size, height: self.size)
            } else {
                Image(systemName: "building.columns")
            }
        }
        .accessibilityHidden(true)
        .task(id: self.source) { await self.load() }
    }

    private func load() async {
        guard let source, let loader else {
            self.image = nil
            return
        }
        let pixels = Int((self.size * self.displayScale).rounded(.up))
        guard let loaded = try? await loader.image(at: source.url, maxPixel: pixels, allowedHost: source.allowedHost)
        else { return }
        self.image = Image(decorative: loaded.cgImage, scale: self.displayScale)
    }
}
