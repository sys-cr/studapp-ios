//
//  LoginAuthorizingView.swift
//  App / Features / Login
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Overlay view shown while the browser auth session is running.
//
//  Layered above the connect screen while the browser session is open.
//  Shows the chosen university, a short explanation, and a cancel button
//  (aborts the browser session).
//

import StudIpCore
import StudIpUI
import SwiftUI

struct LoginAuthorizingView: View {
    let organization: Organization
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: Spacing.xl) {
            ProgressView()
                .controlSize(.large)
                .padding(.bottom, Spacing.s)

            VStack(spacing: Spacing.s) {
                Text("login.authorizing.title")
                    .font(StudAppFont.title3)
                    .multilineTextAlignment(.center)
                Text(verbatim: self.organization.title)
                    .font(StudAppFont.headline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(StudAppColor.textSecondary)
                Text("login.authorizing.message")
                    .font(StudAppFont.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .padding(.top, Spacing.xs)
            }

            Button(role: .cancel) {
                self.onCancel()
            } label: {
                Text("common.cancel")
                    .font(StudAppFont.body)
                    .frame(minHeight: HitTarget.minimum)
                    .frame(maxWidth: .infinity)
            }
            .padding(.top, Spacing.m)
            .accessibilityIdentifier("login.authorizing.cancel")
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.vertical, Spacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .studAppMaterialBackground(.ultraThin)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

// MARK: - Previews

#if DEBUG
    #Preview("Authorizing") {
        LoginAuthorizingView(organization: .previewInstance) {}
    }

    #Preview("Long Org Name") {
        LoginAuthorizingView(organization: .previewLongName) {}
    }

    #Preview("Dark") {
        LoginAuthorizingView(organization: .previewInstance) {}
            .preferredColorScheme(.dark)
    }

    #Preview("Accessibility XXL") {
        LoginAuthorizingView(organization: .previewInstance) {}
            .environment(\.dynamicTypeSize, .accessibility3)
    }
#endif
