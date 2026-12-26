//
//  InstanceConnectView.swift
//  App / Features / Login
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The connect screen: scan the QR code of the Stud.IP profile or enter
//  the address, confirm the instance by name and host, connect, and see
//  whose account the app now uses.
//
//  Pure presentation: the state comes in, the actions go out as closures.
//

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

struct InstanceConnectView: View {
    struct Actions {
        var scan: () -> Void = {}
        var submitAddress: () -> Void = {}
        var openDevServer: (() -> Void)?
        var connect: () -> Void = {}
        var signInWithBrowser: () -> Void = {}
        var back: () -> Void = {}
        var finish: () -> Void = {}
        var retryRegistration: () -> Void = {}
        var abandonRegistration: () -> Void = {}
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let step: LoginViewModel.Step
    @Binding var addressText: String
    let message: ConnectMessage?
    let notice: ConnectNotice?
    /// Prepared mail asking for the connection of a site the app cannot
    /// connect to yet; `nil` hides the offer.
    var connectionRequest: URL?
    var actions = Actions()
    /// Loads the institution's logo from the instance's host; `nil` keeps
    /// the generic institution symbol.
    var logoLoader: RemoteImageLoader?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                if let notice {
                    self.banner(
                        LocalizedStringKey(notice.rawValue),
                        systemImage: "info.circle",
                        tint: StudAppColor.infoOnSurface
                    )
                    .accessibilityIdentifier("connect.notice")
                }
                switch self.step {
                case .address:
                    self.addressSection(discovering: false)
                case .discovering:
                    self.addressSection(discovering: true)
                case let .confirm(candidate):
                    self.confirmSection(candidate, activity: nil)
                case let .connecting(candidate, activity):
                    self.confirmSection(candidate, activity: activity)
                case let .connected(candidate, userName):
                    self.connectedSection(candidate, userName: userName)
                case let .registrationFailed(candidate):
                    self.registrationFailedSection(candidate)
                }
            }
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.xl)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .studAppMainNavBar(title: "connect.title")
    }

    // MARK: - Address

    private func addressSection(discovering: Bool) -> some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            Text("connect.intro")
                .font(StudAppFont.body)
                .foregroundStyle(StudAppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            StudAppPrimaryButton("connect.scan", icon: "qrcode.viewfinder", size: .large) {
                await MainActor.run { self.actions.scan() }
            }
            .disabled(discovering)
            .accessibilityIdentifier("connect.scan")

            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("connect.address.label")
                    .font(StudAppFont.headline)
                TextField("connect.address.placeholder", text: self.$addressText)
                    .font(StudAppFont.body)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .submitLabel(.go)
                    .onSubmit { self.actions.submitAddress() }
                    .padding(Spacing.m)
                    .frame(minHeight: HitTarget.minimum)
                    .background(StudAppColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: Radius.button))
                    .disabled(discovering)
                    .accessibilityIdentifier("connect.address.field")
                Text("connect.address.hint")
                    .font(StudAppFont.footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
            }

            if let message {
                self.errorText(message)
            }
            if let connectionRequest, !discovering {
                self.connectionRequestCard(connectionRequest)
            }

            let continueDisabled = discovering || self.addressText.trimmingCharacters(in: .whitespaces).isEmpty
            Button {
                self.actions.submitAddress()
            } label: {
                HStack(spacing: Spacing.s) {
                    if discovering { ProgressView() }
                    Text(discovering ? "connect.address.checking" : "connect.address.continue")
                        .font(StudAppFont.body)
                }
                .frame(maxWidth: .infinity, minHeight: HitTarget.minimum)
            }
            .buttonStyle(ContinueButtonStyle())
            .disabled(continueDisabled)
            .accessibilityIdentifier("connect.address.continue")

            if let openDevServer = self.actions.openDevServer {
                Button(action: openDevServer) {
                    // Frame and shape inside the label, so the tap target
                    // and the accessibility frame are 44 pt tall.
                    Text("connect.dev_instance")
                        .font(StudAppFont.callout)
                        .frame(minHeight: HitTarget.minimum)
                        .contentShape(Rectangle())
                }
                .disabled(discovering)
                .accessibilityIdentifier("connect.dev_instance")
            }
        }
    }

    /// The site has no Stud.App connection yet: say so kindly and offer a
    /// prepared mail to the Stud.App support.
    private func connectionRequestCard(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("connect.request.title")
                .font(StudAppFont.headline)
                .accessibilityAddTraits(.isHeader)
            Text("connect.request.body")
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Link(destination: url) {
                Label("connect.request.action", systemImage: "envelope")
                    .font(StudAppFont.body)
                    .frame(maxWidth: .infinity, minHeight: HitTarget.minimum)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("connect.request")
        }
        .padding(Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StudAppColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: Radius.card))
    }

    // MARK: - Confirmation

    private func confirmSection(_ candidate: ConnectCandidate, activity: LoginViewModel.Activity?) -> some View {
        let busy = activity != nil
        return VStack(alignment: .leading, spacing: Spacing.l) {
            Text("connect.confirm.title")
                .font(StudAppFont.title2)
                .accessibilityAddTraits(.isHeader)

            self.instanceCard(candidate)

            Text(self.confirmHint(candidate))
                .font(StudAppFont.subheadline)
                .foregroundStyle(StudAppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if candidate.pairingUnavailable {
                self.banner(
                    "connect.confirm.pairing_unavailable",
                    systemImage: "exclamationmark.triangle",
                    tint: StudAppColor.warning
                )
            }
            if let message {
                self.errorText(message)
            }
            if activity == .registering {
                Label("connect.progress.registering", systemImage: "iphone")
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(StudAppColor.textSecondary)
            }

            StudAppPrimaryButton(
                candidate.canRedeem ? "connect.confirm.connect" : "connect.confirm.browser",
                icon: candidate.canRedeem ? "link" : "safari",
                size: .large,
                isLoading: busy
            ) {
                await MainActor.run { self.actions.connect() }
            }
            .accessibilityIdentifier("connect.confirm.primary")

            if candidate.canRedeem {
                Button("connect.confirm.browser_instead", action: self.actions.signInWithBrowser)
                    .font(StudAppFont.callout)
                    .frame(maxWidth: .infinity, minHeight: HitTarget.minimum)
                    .disabled(busy)
                    .accessibilityIdentifier("connect.confirm.browser_instead")
            }
            Button("connect.confirm.other_address", action: self.actions.back)
                .font(StudAppFont.callout)
                .frame(maxWidth: .infinity, minHeight: HitTarget.minimum)
                .accessibilityIdentifier("connect.confirm.other_address")
        }
    }

    private func confirmHint(_ candidate: ConnectCandidate) -> LocalizedStringKey {
        candidate.canRedeem ? "connect.confirm.pairing_hint" : "connect.confirm.browser_hint"
    }

    /// Name and host, the host set apart: it is what the person checks.
    private func instanceCard(_ candidate: ConnectCandidate) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            // Icon beside the name only while there is room; at the large
            // accessibility sizes it would squeeze the name into syllables.
            let layout = self.dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.s))
            layout {
                InstitutionLogo(
                    source: InstitutionLogoSource(organization: candidate.organization),
                    loader: self.logoLoader,
                    size: 28
                )
                .foregroundStyle(StudAppColor.accent)
                Text(verbatim: candidate.organization.title)
                    .font(StudAppFont.title3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text("connect.confirm.host_label")
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.textSecondary)
                self.addressText(candidate.address)
            }
            .accessibilityElement(children: .combine)
        }
        .padding(Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StudAppColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: Radius.card))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("connect.confirm.instance")
    }

    /// The whole address in full size. Its end names who runs the site, so
    /// a long one wraps between its parts instead of shrinking or being
    /// cut there.
    private func addressText(_ address: InstanceAddress) -> some View {
        // Zero-width spaces let the line break between the parts. The last two
        // of the host stay together where the text size leaves room for them.
        let labels = address.authority.split(separator: ".")
        let kept = self.dynamicTypeSize.isAccessibilitySize ? 1 : 2
        let wrapping = labels.dropLast(kept).map { "\($0).\u{200B}" }.joined()
            + labels.suffix(kept).joined(separator: ".")
            + address.basePath.replacingOccurrences(of: "/", with: "\u{200B}/")
        return ViewThatFits(in: .horizontal) {
            Text(verbatim: address.id)
                .lineLimit(1)
                .textSelection(.enabled)
            Text(verbatim: wrapping)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(Text(verbatim: address.id))
        }
        .font(StudAppFont.code)
        // No language, no hyphenation: a hyphen that is not in the address
        // would make it another one.
        .typesettingLanguage(Locale.Language(identifier: "zxx"))
    }

    // MARK: - Connected

    private func connectedSection(_ candidate: ConnectCandidate, userName: String?) -> some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 48))
                .foregroundStyle(StudAppColor.successOnSurface)
                .accessibilityHidden(true)
            Text("connect.done.title")
                .font(StudAppFont.title2)
                .accessibilityAddTraits(.isHeader)
            if let userName {
                Text(String(format: String(localized: "connect.done.signed_in_as"), userName))
                    .font(StudAppFont.headline)
                    .accessibilityIdentifier("connect.done.user")
            }
            self.instanceCard(candidate)
            StudAppPrimaryButton("connect.done.continue", icon: "arrow.right", size: .large) {
                await MainActor.run { self.actions.finish() }
            }
            .accessibilityIdentifier("connect.done.continue")
        }
    }

    // MARK: - Pieces

    /// Signed in, device not registered: try again or give up. Mirrors Android.
    private func registrationFailedSection(_ candidate: ConnectCandidate) -> some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            Text("connect.registration_failed.title")
                .font(StudAppFont.title2)
                .accessibilityAddTraits(.isHeader)
            Text(String(format: String(localized: "connect.registration_failed.body"), candidate.organization.title))
                .font(StudAppFont.body)
                .foregroundStyle(StudAppColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            StudAppPrimaryButton("connect.registration_failed.retry", icon: "arrow.clockwise", size: .large) {
                await MainActor.run { self.actions.retryRegistration() }
            }
            .accessibilityIdentifier("connect.registration_failed.retry")
            Button("connect.registration_failed.abandon", action: self.actions.abandonRegistration)
                .frame(maxWidth: .infinity, minHeight: HitTarget.minimum)
                .accessibilityIdentifier("connect.registration_failed.abandon")
        }
    }

    private func errorText(_ message: ConnectMessage) -> some View {
        Label {
            Text(LocalizedStringKey(message.rawValue))
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.circle")
        }
        .font(StudAppFont.subheadline)
        .foregroundStyle(StudAppColor.dangerOnSurface)
        .accessibilityIdentifier("connect.message")
    }

    private func banner(_ text: LocalizedStringKey, systemImage: String, tint: Color) -> some View {
        Label {
            Text(text)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
        }
        .font(StudAppFont.subheadline)
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StudAppColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: Radius.card))
    }
}

// MARK: - Previews

/// The bordered look of the continue button. The system's bordered style
/// fades a disabled label below readable contrast; here the label turns
/// secondary text on a neutral fill, which still reads as inactive.
private struct ContinueButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.vertical, Spacing.s)
            .padding(.horizontal, Spacing.m)
            .foregroundStyle(self.labelStyle)
            .background(RoundedRectangle(cornerRadius: Radius.button).fill(self.fillStyle))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(RoundedRectangle(cornerRadius: Radius.button))
    }

    private var labelStyle: AnyShapeStyle {
        self.isEnabled ? AnyShapeStyle(.tint) : AnyShapeStyle(StudAppColor.textSecondary)
    }

    private var fillStyle: AnyShapeStyle {
        self.isEnabled ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(StudAppColor.backgroundSecondary)
    }
}

#if DEBUG
    extension ConnectCandidate {
        /// Preview and snapshot fixture on the reserved example domain.
        static func preview(
            code: Bool,
            pairing: Bool = true,
            address: InstanceAddress = .preview
        ) -> ConnectCandidate {
            ConnectCandidate(
                address: address,
                discovery: InstanceDiscovery(organization: .previewInstance, supportsPairing: pairing),
                code: code ? PairingCode("7K2M9QX4T8WZ3RBN6FJ5HCDV0A") : nil
            )
        }
    }

    extension InstanceAddress {
        // swiftlint:disable:next force_try
        static let preview = try! InstanceAddress(authority: "studip.example.org", allowLoopback: false)

        /// A host that starts like a known one; its end tells the truth.
        // swiftlint:disable:next force_try
        static let previewLong = try! InstanceAddress(
            authority: "studip.uni-musterstadt.de.anmeldung-portal.hochschule-sachsen-anhalt-mitte.example.org",
            basePath: "/studip",
            allowLoopback: false
        )
    }

    extension Organization {
        /// Preview and snapshot fixture on the reserved example domain.
        static let previewInstance: Organization = {
            func url(_ path: String) -> URL {
                guard let url = URL(string: "https://studip.example.org" + path) else {
                    preconditionFailure("preview fixture URL is broken: \(path)")
                }
                return url
            }
            return Organization(
                id: "studip.example.org",
                title: "Universität Musterstadt",
                shortTitle: "UMS",
                jsonApiBaseUrl: url("/jsonapi.php/v1/"),
                oauth2AuthorizeUrl: url("/dispatch.php/api/oauth2/authorize"),
                oauth2TokenUrl: url("/jsonapi.php/v1/app-connect/token"),
                oauth2ClientId: "7",
                oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
                oauth2Scopes: ["api"],
                studipVersion: "6.3",
                features: ["courses", "messages"]
            )
        }()
    }

    extension Organization {
        /// Stress fixture with an unusually long institution name.
        static let previewLongName = Organization(
            id: "hochschule.example.org",
            title: "Hochschule für angewandte Wissenschaften und Lehre Sachsen-Anhalt-Mitte",
            shortTitle: "HAW SAM",
            jsonApiBaseUrl: Organization.previewInstance.jsonApiBaseUrl,
            oauth2AuthorizeUrl: Organization.previewInstance.oauth2AuthorizeUrl,
            oauth2TokenUrl: Organization.previewInstance.oauth2TokenUrl,
            oauth2ClientId: "7",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: "6.3",
            features: ["courses"]
        )
    }

    #Preview("Address") {
        NavigationStack {
            InstanceConnectView(step: .address, addressText: .constant(""), message: nil, notice: nil)
        }
    }

    #Preview("Not connected yet") {
        NavigationStack {
            InstanceConnectView(
                step: .address,
                addressText: .constant("studip.example.org"),
                message: .notAvailable,
                notice: nil,
                connectionRequest: ConnectionRequest.mailtoURL(for: .preview)
            )
        }
    }

    #Preview("Confirm with code") {
        NavigationStack {
            InstanceConnectView(
                step: .confirm(.preview(code: true)),
                addressText: .constant(""),
                message: nil,
                notice: nil
            )
        }
    }

    #Preview("Code rejected") {
        NavigationStack {
            InstanceConnectView(
                step: .confirm(.preview(code: false)),
                addressText: .constant(""),
                message: .codeRejected,
                notice: nil
            )
        }
    }

    #Preview("Connected") {
        NavigationStack {
            InstanceConnectView(
                step: .connected(.preview(code: false), userName: "Test Autor"),
                addressText: .constant(""),
                message: nil,
                notice: nil
            )
        }
    }
#endif
