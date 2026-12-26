//
//  ProfileAvatarButton.swift
//  App / Features / Profile
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The user's Stud.IP profile picture in the overview's header; a tap opens
//  the settings. Initials stand in until the picture is loaded, and when the
//  profile has none. Pictures load only from the institution's own host.
//

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

struct ProfileAvatarButton: View {
    let viewModel: ProfileViewModel?
    let loader: RemoteImageLoader
    /// Host the picture may come from (the Stud.IP instance).
    let allowedHost: String
    let action: () -> Void

    @Environment(\.displayScale) private var displayScale
    @State private var image: Image?
    /// Where ``image`` comes from.
    @State private var imageURL: URL?

    var body: some View {
        StudAppAvatarBubble(
            initials: self.profile?.initials ?? "",
            image: self.image,
            a11yLabel: "navbar.profile.a11y",
            action: self.action
        )
        .accessibilityIdentifier("home.profile")
        .task(id: self.profile?.avatarURL) { await self.load() }
    }

    private var profile: UserProfile? {
        guard case let .loaded(profile, _)? = self.viewModel?.viewState else { return nil }
        return profile
    }

    private func load() async {
        let url = self.profile?.avatarURL
        // A removed or changed picture must not leave the old one behind.
        if url != self.imageURL {
            self.image = nil
            self.imageURL = nil
        }
        guard let url else { return }
        // Room for the bubble at the largest text size it grows to (38 pt).
        let pixels = Int((38 * self.displayScale).rounded(.up))
        guard let loaded = try? await self.loader.image(at: url, maxPixel: pixels, allowedHost: self.allowedHost) else {
            return
        }
        self.imageURL = url
        self.image = Image(decorative: loaded.cgImage, scale: self.displayScale)
    }
}
