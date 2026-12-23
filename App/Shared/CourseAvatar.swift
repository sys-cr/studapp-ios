//
//  CourseAvatar.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The avatar of a course: the picture it set in Stud.IP, its monogram
//  while that loads, when it cannot be loaded and when there is none.
//  Pictures load only from the institution's own host.
//

import StudIpPlatform
import StudIpUI
import SwiftUI

/// Where course pictures may come from and who loads them.
struct CoursePictureSource {
    let loader: RemoteImageLoader
    /// The Stud.IP instance's host; empty until the session is loaded.
    let allowedHost: String
}

/// Loads the picture and feeds the display-only ``StudAppCourseAvatar``.
struct CourseAvatar: View {
    let backgroundColor: Color
    let monogram: String
    let url: URL?
    let source: CoursePictureSource?
    var size: StudAppCourseAvatarSize = .listRow

    /// What is asked for; a change starts a new load.
    private struct Request: Equatable {
        let url: URL
        let allowedHost: String
        let maxPixel: Int
    }

    @Environment(\.displayScale) private var displayScale
    /// The last picture with its request, so a row never shows the picture
    /// of an address it no longer has.
    @State private var loaded: (request: Request, image: LoadedImage)?

    var body: some View {
        StudAppCourseAvatar(
            backgroundColor: self.backgroundColor,
            monogram: self.monogram,
            size: self.size,
            image: self.picture.map { Image(decorative: $0.cgImage, scale: self.displayScale) }
        )
        .task(id: self.request) { await self.load() }
    }

    private var request: Request? {
        guard let url, let source else { return nil }
        let pixels = Int((self.size.dimension * self.displayScale).rounded(.up))
        return Request(url: url, allowedHost: source.allowedHost, maxPixel: pixels)
    }

    private var picture: LoadedImage? {
        guard let request else { return nil }
        if let loaded, loaded.request == request { return loaded.image }
        return self.source?.loader.cachedImage(
            at: request.url, maxPixel: request.maxPixel, allowedHost: request.allowedHost
        )
    }

    private func load() async {
        guard let request, let loader = self.source?.loader,
              let image = try? await loader.image(
                  at: request.url, maxPixel: request.maxPixel, allowedHost: request.allowedHost
              )
        else { return }
        self.loaded = (request, image)
    }
}
