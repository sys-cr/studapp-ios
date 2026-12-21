//
//  ServerProblemNotice.swift
//  App / Shell
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The alert for a failed app call (``ServerProblemReporter``): the details,
//  a button that copies them, and – where the institution names a support
//  address – one that opens a prepared mail.
//

import StudIpCore
import SwiftUI
import UIKit

extension View {
    /// Shows the problem `reporter` holds. `supportEmail` is the validated
    /// support address of the institution, `nil` when it names none.
    func serverProblemNotice(_ reporter: ServerProblemReporter, supportEmail: String?) -> some View {
        self.modifier(ServerProblemNotice(supportEmail: supportEmail, reporter: reporter))
    }
}

private struct ServerProblemNotice: ViewModifier {
    let supportEmail: String?
    let reporter: ServerProblemReporter
    @Environment(\.openURL) private var openURL
    /// Address of a mail no app took, for the hint that names it.
    @State private var unreachableAddress: String?

    func body(content: Content) -> some View {
        content
            .alert(
                Text("problem.alert.title"),
                isPresented: Binding(
                    get: { self.reporter.current != nil },
                    set: { if $0 == false { self.reporter.dismiss() } }
                ),
                presenting: self.reporter.current,
                actions: { problem in
                    Button("problem.alert.copy") {
                        UIPasteboard.general.string = ServerProblemReporter.details(of: problem)
                        self.reporter.dismiss()
                    }
                    if let supportEmail {
                        Button("problem.alert.mail") { self.write(to: supportEmail, about: problem) }
                    }
                    Button("problem.alert.dismiss", role: .cancel) { self.reporter.dismiss() }
                },
                message: { problem in
                    Text(ServerProblemReporter.message(for: problem))
                }
            )
            // On a view of its own: two alerts on one view shadow each other.
            .background {
                Color.clear.alert(
                    "feat.moderation.report.no_mail.title",
                    isPresented: Binding(
                        get: { self.unreachableAddress != nil },
                        set: { if $0 == false { self.unreachableAddress = nil } }
                    ),
                    actions: { Button("common.ok", role: .cancel) {} },
                    message: { Text("feat.moderation.report.no_mail.message \(self.unreachableAddress ?? "")") }
                )
            }
    }

    private func write(to address: String, about problem: JsonApiServerProblem) {
        self.reporter.dismiss()
        guard let url = ServerProblemReporter.mailtoURL(to: address, about: problem) else { return }
        self.openURL(url) { accepted in
            if accepted == false { self.unreachableAddress = address }
        }
    }
}
