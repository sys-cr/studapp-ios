//
//  LoginRootView.swift
//  App / Features / Login
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Root view of the login feature: the connect screen, the QR scanner
//  with its camera permission, and the overlay while the browser sign-in
//  runs.
//
//  Lives as an app-internal feature (no dedicated SPM package); no
//  cross-imports between feature folders (convention enforced by a
//  SwiftLint custom rule).
//

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

struct LoginRootView: View {
    @Bindable var viewModel: LoginViewModel
    let onCompleteLogin: () -> Void
    /// Loads the logo on the connect confirmation.
    var logoLoader: RemoteImageLoader?

    @State private var camera = CameraAccessFlow()

    var body: some View {
        NavigationStack {
            InstanceConnectView(
                step: self.viewModel.step,
                addressText: self.$viewModel.addressText,
                message: self.viewModel.message,
                notice: self.viewModel.notice,
                connectionRequest: self.viewModel.connectionRequestURL,
                actions: self.actions,
                logoLoader: self.logoLoader
            )
        }
        .fullScreenCover(item: self.authorizingBinding) { org in
            LoginAuthorizingView(organization: org) {
                self.viewModel.cancelAuthorization()
            }
        }
        .sheet(isPresented: self.$camera.isScanning) {
            QRScannerSheet { text in
                self.viewModel.handleScan(text)
            }
        }
        .cameraAccessAlerts(self.$camera)
        .onChange(of: self.viewModel.didCompleteLogin) { _, completed in
            if completed { self.onCompleteLogin() }
        }
    }

    private var actions: InstanceConnectView.Actions {
        let viewModel = self.viewModel
        var actions = InstanceConnectView.Actions(
            scan: { self.camera.start() },
            submitAddress: { Task { await viewModel.submitAddress() } },
            connect: { Task { await viewModel.connect() } },
            signInWithBrowser: { Task { await viewModel.signInWithBrowser() } },
            back: { viewModel.back() },
            finish: { viewModel.finish() },
            retryRegistration: { Task { await viewModel.retryRegistration() } },
            abandonRegistration: { viewModel.abandonRegistration() }
        )
        if viewModel.devServer != nil {
            actions.openDevServer = { Task { await viewModel.openDevServer() } }
        }
        return actions
    }

    /// Bridges `viewModel.authorizing` to the `item:` of the cover.
    private var authorizingBinding: Binding<Organization?> {
        Binding(
            get: { self.viewModel.authorizing },
            set: { newValue in
                if newValue == nil { self.viewModel.authorizing = nil }
            }
        )
    }
}
