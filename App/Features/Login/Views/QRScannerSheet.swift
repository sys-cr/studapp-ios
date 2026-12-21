//
//  QRScannerSheet.swift
//  App / Features / Login
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Scanner for the QR code on the "Stud.App connection" page of the
//  Stud.IP profile. Reads QR codes only, on the device, and hands every
//  decoded text to the connect flow, which accepts nothing but a landing
//  page URL or a connect link. No image is kept.
//
//  The camera is asked for only when the person taps "Scan", after a short
//  explanation; without it the address field works as before.
//

import AVFoundation
import StudIpUI
import SwiftUI
import UIKit

// MARK: - Permission

/// Where the camera permission stands for the scan button.
struct CameraAccessFlow {
    var isScanning = false
    var isExplaining = false
    var isDenied = false

    /// The scan button was tapped.
    mutating func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: self.isScanning = true
        case .notDetermined: self.isExplaining = true
        default: self.isDenied = true
        }
    }
}

extension View {
    /// The explanation before the system dialog and the hint after a refusal.
    func cameraAccessAlerts(_ flow: Binding<CameraAccessFlow>) -> some View {
        self
            .alert("connect.camera.explain.title", isPresented: flow.isExplaining) {
                Button("connect.camera.explain.continue") {
                    Task {
                        let granted = await AVCaptureDevice.requestAccess(for: .video)
                        flow.wrappedValue.isScanning = granted
                        flow.wrappedValue.isDenied = granted == false
                    }
                }
                Button("common.cancel", role: .cancel) {}
            } message: {
                Text("connect.camera.explain.message")
            }
            .alert("connect.camera.denied.title", isPresented: flow.isDenied) {
                Button("connect.camera.denied.settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button("common.ok", role: .cancel) {}
            } message: {
                Text("connect.camera.denied.message")
            }
    }
}

// MARK: - Sheet

/// Full-height sheet with the camera preview and a hint line.
struct QRScannerSheet: View {
    /// Returns `true` when the text was a Stud.IP code; the sheet closes then.
    let onCode: (String) -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var rejected = false
    @State private var cameraMissing = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Color.black.ignoresSafeArea()
                if self.cameraMissing {
                    Text("connect.scan.unavailable")
                        .font(StudAppFont.body)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(Spacing.xl)
                        .frame(maxHeight: .infinity)
                } else {
                    QRCameraView(onCode: self.handle, onUnavailable: { self.cameraMissing = true })
                        .ignoresSafeArea()
                        .accessibilityLabel(Text("connect.scan.a11y_preview"))
                }
                Text(self.rejected ? "connect.scan.not_a_code" : "connect.scan.hint")
                    .font(StudAppFont.subheadline)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(Spacing.m)
                    .frame(maxWidth: .infinity)
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: Radius.card))
                    .padding(Spacing.l)
                    .accessibilityIdentifier("connect.scan.hint")
            }
            .navigationTitle(Text("connect.scan.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { self.dismiss() }
                        .accessibilityIdentifier("connect.scan.cancel")
                }
            }
        }
    }

    private func handle(_ text: String) {
        if self.onCode(text) {
            self.dismiss()
        } else {
            self.rejected = true
        }
    }
}

// MARK: - Camera

/// Camera preview that reports decoded QR codes, each distinct text once.
private struct QRCameraView: UIViewControllerRepresentable {
    let onCode: (String) -> Void
    let onUnavailable: () -> Void

    func makeUIViewController(context _: Context) -> QRCameraController {
        let controller = QRCameraController()
        controller.onCode = self.onCode
        controller.onUnavailable = self.onUnavailable
        return controller
    }

    func updateUIViewController(_ controller: QRCameraController, context _: Context) {
        controller.onCode = self.onCode
    }
}

private final class QRCameraController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?
    var onUnavailable: (() -> Void)?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "de.studapp2.open.qr-scanner")
    private var preview: AVCaptureVideoPreviewLayer?
    private var lastText: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        guard self.configure() else {
            self.onUnavailable?()
            return
        }
        let preview = AVCaptureVideoPreviewLayer(session: self.session)
        preview.videoGravity = .resizeAspectFill
        self.view.layer.addSublayer(preview)
        self.preview = preview
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        self.preview?.frame = self.view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        let session = self.session
        self.sessionQueue.async { if session.inputs.isEmpty == false { session.startRunning() } }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        let session = self.session
        self.sessionQueue.async { session.stopRunning() }
    }

    private func configure() -> Bool {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              self.session.canAddInput(input)
        else { return false }
        let output = AVCaptureMetadataOutput()
        self.session.beginConfiguration()
        self.session.addInput(input)
        guard self.session.canAddOutput(output) else {
            self.session.commitConfiguration()
            return false
        }
        self.session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = output.availableMetadataObjectTypes.contains(.qr) ? [.qr] : []
        self.session.commitConfiguration()
        return true
    }

    /// Delivered on the main queue (see `configure`).
    nonisolated func metadataOutput(
        _: AVCaptureMetadataOutput,
        didOutput objects: [AVMetadataObject],
        from _: AVCaptureConnection
    ) {
        let texts = objects.compactMap { ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }
        MainActor.assumeIsolated { self.receive(texts) }
    }

    private func receive(_ texts: [String]) {
        guard let text = texts.first, text != self.lastText else { return }
        self.lastText = text
        self.onCode?(text)
    }
}
