//
// BlubberRemoteMedia.swift
// App / Features / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Loads avatars and inline pictures through the shared image loader and
// feeds the display-only components. Pictures from a foreign host are
// never fetched automatically; they open in the browser on tap.
//

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

/// Where chat pictures may come from and who loads them.
struct BlubberMediaContext {
    let loader: RemoteImageLoader
    let allowedHost: String
}

/// Avatar of a comment author.
struct BlubberRemoteAvatar: View {
    let name: String?
    let url: URL?
    let context: BlubberMediaContext

    @Environment(\.displayScale) private var displayScale
    @State private var image: LoadedImage?

    var body: some View {
        BlubberAvatar(name: self.name, image: self.image?.cgImage)
            .task(id: self.url) {
                let host = self.context.allowedHost
                guard let url, BlubberMediaPolicy.isLoadable(url, allowedHost: host) else { return }
                let pixels = BlubberMediaPolicy.targetPixelSize(
                    points: Double(BlubberAvatar.size), scale: self.displayScale
                )
                self.image = try? await self.context.loader.image(at: url, maxPixel: pixels, allowedHost: host)
            }
    }
}

/// The pictures of one message, below its text.
struct BlubberRemoteImages: View {
    let urls: [URL]
    let context: BlubberMediaContext

    @Environment(\.displayScale) private var displayScale
    @Environment(\.openURL) private var openURL
    @State private var loaded: [URL: LoadedImage] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            ForEach(self.urls, id: \.self) { url in
                BlubberImageTile(
                    state: self.state(for: url),
                    label: "feat.blubber.media.image.a11y",
                    externalTitle: "feat.blubber.media.external",
                    hint: "feat.blubber.media.open.a11y_hint",
                    action: { self.openURL(url) }
                )
            }
        }
        .task(id: self.urls) { await self.load() }
    }

    private func state(for url: URL) -> BlubberImageTileState {
        guard BlubberMediaPolicy.isLoadable(url, allowedHost: self.context.allowedHost) else { return .external }
        if let image = self.loaded[url] { return .loaded(image.cgImage) }
        return .placeholder
    }

    private func load() async {
        let host = self.context.allowedHost
        let pixels = BlubberMediaPolicy.targetPixelSize(
            points: Double(BlubberImageTile.width), scale: self.displayScale
        )
        for url in self.urls where BlubberMediaPolicy.isLoadable(url, allowedHost: host) {
            if let image = try? await self.context.loader.image(at: url, maxPixel: pixels, allowedHost: host) {
                self.loaded[url] = image
            }
        }
    }
}
