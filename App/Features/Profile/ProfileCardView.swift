//
//  ProfileCardView.swift
//  App / Features / Profile
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Profile card.
//
//  Embedded as the first section in the ``SettingsView``: avatar
//  (the Stud.IP profile picture, which is the Stud.IP default avatar for a
//  profile without its own; initials until it is loaded or when it cannot
//  be), display name, university title, role badge, visible mail. The
//  logout button stays in a separate section of the ``SettingsView`` –
//  this card is purely presentational, **no business logic**. Pictures
//  load only from the institution's own host.
//

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

struct ProfileCardView: View {
    @Bindable var viewModel: ProfileViewModel
    /// Loads the profile picture; without it the card shows the initials.
    var loader: RemoteImageLoader?
    /// Host the picture may come from (the Stud.IP instance).
    var allowedHost: String?

    /// Grows with the text so the initials never outgrow their circle.
    @ScaledMetric(relativeTo: .headline) private var avatarSize: CGFloat = 52
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.displayScale) private var displayScale
    /// The last picture with its request, so the card never shows the picture
    /// of another profile.
    @State private var loaded: (request: PictureRequest, image: LoadedImage)?

    /// What is asked for; a change starts a new load.
    private struct PictureRequest: Equatable {
        let url: URL
        let allowedHost: String
        let maxPixel: Int
    }

    var body: some View {
        Group {
            switch self.viewModel.viewState {
            case .loading:
                self.loadingView
            case let .loaded(profile, organizationTitle):
                self.content(profile: profile, organizationTitle: organizationTitle)
            case let .error(message):
                self.errorView(LocalizedStringKey(message))
            }
        }
        .task { await self.viewModel.load() }
        .task(id: self.pictureRequest) { await self.loadPicture() }
    }

    private var pictureRequest: PictureRequest? {
        guard case let .loaded(profile, _) = self.viewModel.viewState,
              let url = profile.avatarURL, let allowedHost
        else { return nil }
        let pixels = Int((self.avatarSize * self.displayScale).rounded(.up))
        return PictureRequest(url: url, allowedHost: allowedHost, maxPixel: pixels)
    }

    private var picture: LoadedImage? {
        guard let request = self.pictureRequest else { return nil }
        if let loaded, loaded.request == request { return loaded.image }
        return self.loader?.cachedImage(
            at: request.url, maxPixel: request.maxPixel, allowedHost: request.allowedHost
        )
    }

    private func loadPicture() async {
        guard let request = self.pictureRequest, let loader,
              let image = try? await loader.image(
                  at: request.url, maxPixel: request.maxPixel, allowedHost: request.allowedHost
              )
        else { return }
        self.loaded = (request, image)
    }

    // MARK: - Content

    /// Avatar beside the text; above it at accessibility sizes, where a
    /// grown avatar would leave the name a few letters of width.
    private func content(profile: UserProfile, organizationTitle: String) -> some View {
        let layout = self.dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.m))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.m))
        return layout {
            self.avatar(profile: profile)

            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(verbatim: profile.formattedName.isEmpty
                    ? profile.username
                    : profile.formattedName)
                    .font(StudAppFont.body)
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)

                Text(verbatim: organizationTitle)
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(StudAppColor.textSecondary)

                VStack(alignment: .leading, spacing: Spacing.xs) {
                    self.roleBadge(role: profile.role)
                    if let email = profile.email, !email.isEmpty { // reason: logical NOT on Bool
                        Text(verbatim: email)
                            .font(StudAppFont.footnote)
                            .foregroundStyle(StudAppColor.textSecondary)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.l)
        .studAppAuroraRim()
        .accessibilityIdentifier("settings.profile")
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("feat.profile.card.a11y_label"))
        .accessibilityValue(Text(verbatim: self.a11yValue(
            profile: profile,
            organizationTitle: organizationTitle
        )))
    }

    /// The profile picture, or white initials on the accent fill – the
    /// colour schemes keep that pair readable in every scheme.
    private func avatar(profile: UserProfile) -> some View {
        Group {
            if let picture {
                Image(decorative: picture.cgImage, scale: self.displayScale)
                    .resizable()
                    .scaledToFill()
                    .frame(width: self.avatarSize, height: self.avatarSize)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
            } else {
                Text(verbatim: profile.initials)
                    .font(StudAppFont.headline)
                    .foregroundStyle(.white)
                    .frame(width: self.avatarSize, height: self.avatarSize)
                    .background(StudAppColor.accent, in: Circle())
            }
        }
        .accessibilityHidden(true)
    }

    private func roleBadge(role: GlobalRole) -> some View {
        Text(self.roleLabel(role))
            .font(StudAppFont.caption.weight(.semibold))
            .foregroundStyle(StudAppColor.accentOnSoft)
            .padding(.horizontal, Spacing.s)
            .padding(.vertical, Spacing.xxs)
            .background(StudAppColor.accentSoft, in: Capsule())
            .accessibilityLabel(Text("feat.profile.role.a11y_label"))
            .accessibilityValue(Text(self.roleLabel(role)))
    }

    /// Returns the translated label of the role as a
    /// ``LocalizedStringResource`` so that both `Text(...)` (UI
    /// render) and `String(localized: ...)` (VoiceOver value) accept
    /// it.
    private func roleLabel(_ role: GlobalRole) -> LocalizedStringResource {
        switch role {
        case .root: LocalizedStringResource("feat.profile.role.root")
        case .admin: LocalizedStringResource("feat.profile.role.admin")
        case .dozent: LocalizedStringResource("feat.profile.role.dozent")
        case .tutor: LocalizedStringResource("feat.profile.role.tutor")
        case .autor: LocalizedStringResource("feat.profile.role.autor")
        case .user: LocalizedStringResource("feat.profile.role.user")
        }
    }

    private func a11yValue(profile: UserProfile, organizationTitle: String) -> String {
        let parts = [
            profile.formattedName,
            organizationTitle,
            String(localized: self.roleLabel(profile.role)),
            profile.email ?? ""
        ].filter { !$0.isEmpty } // reason: logical NOT on Bool
        return parts.joined(separator: ", ")
    }

    // MARK: - Loading / Error

    private var loadingView: some View {
        HStack(spacing: Spacing.m) {
            ProgressView()
                .controlSize(.regular)
            Text("feat.profile.loading.message")
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Spacing.s)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("feat.profile.loading.a11y_label"))
    }

    private func errorView(_ message: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: Spacing.s) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(StudAppColor.warning)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("feat.profile.error.title")
                    .font(StudAppFont.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(message)
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
            }
        }
        .padding(.vertical, Spacing.xs)
    }
}

// MARK: - Previews

#Preview("Loaded – Student") {
    let vm = ProfileViewModel(initialState: .loaded(
        UserProfile(
            id: "deadbeef",
            orgId: "nord",
            username: "dev_student",
            formattedName: "Max Mustermann",
            givenName: "Max",
            familyName: "Mustermann",
            namePrefix: nil,
            nameSuffix: nil,
            role: .autor,
            email: "max@example.com"
        ),
        organizationTitle: "Universität Nordstadt"
    ))
    return Form { ProfileCardView(viewModel: vm) }
}

#Preview("Loaded – Lecturer") {
    let vm = ProfileViewModel(initialState: .loaded(
        UserProfile(
            id: "decade",
            orgId: "nord",
            username: "k.sommer",
            formattedName: "Prof. Dr. Karin Sommer",
            givenName: "Karin",
            familyName: "Sommer",
            namePrefix: "Prof. Dr.",
            nameSuffix: nil,
            role: .dozent,
            email: nil
        ),
        organizationTitle: "Entwicklungs-Hochschule"
    ))
    return Form { ProfileCardView(viewModel: vm) }
}

#Preview("Loading") {
    let vm = ProfileViewModel(initialState: .loading)
    return Form { ProfileCardView(viewModel: vm) }
}

#Preview("Error") {
    let vm = ProfileViewModel(initialState: .error("feat.profile.error.network"))
    return Form { ProfileCardView(viewModel: vm) }
}
