//
//  ExportFailureAlert.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Says that a file for sharing or printing could not be written, so a tap on
//  the export never ends without an answer.
//

import SwiftUI

extension View {
    func exportFailureAlert(isPresented: Binding<Bool>) -> some View {
        self.alert("common.export.failed.title", isPresented: isPresented) {
            Button("common.ok", role: .cancel) {}
        } message: {
            Text("common.export.failed.message")
        }
    }
}
