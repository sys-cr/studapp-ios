//
//  ProjectAttribution.swift
//  App / Config
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Author, copyright year, website and license of the app, held in one
//  place. Settings → About builds the app's Appropriate Legal Notices
//  (GPL-3.0) from these values: the notice sentence below the group, the
//  author and license rows and the bundled license texts.
//  `SUPPLEMENTAL-TERMS.txt` (GPL-3.0 section 7) requires those notices to
//  keep the attribution "Stud.App by Bodo Steffen" and the license notice;
//  wording, place and design are free.
//

import Foundation
import StudIpCore

/// The facts the About screen's legal notices name: author, copyright
/// year, license, plus the website and the support address.
struct ProjectAttribution: Equatable {
    /// Original author, shown verbatim (a name, not localized).
    let author: String
    /// Year of the copyright notice, shown verbatim (not number-formatted).
    let copyrightYear: String
    /// Project website.
    let website: URL
    /// SPDX identifier of the license.
    let licenseIdentifier: String
    /// Support of the app itself. Reports about barriers in the app go
    /// here, not to the institution: the app is what they are about.
    let supportEmail: String
    /// License texts bundled with the app, in display order: the app's own,
    /// the third-party notices, then the texts those refer to.
    let documents: [LicenseDocument]

    static let current = ProjectAttribution(
        author: "Bodo Steffen",
        copyrightYear: "2026",
        website: .assert("https://studapp2.de"),
        licenseIdentifier: "GPL-3.0-or-later",
        supportEmail: "support@studapp2.de",
        documents: [.gpl, .supplementalTerms, .storeException, .thirdPartyNotices] + LicenseDocument.components
    )

    /// Website as shown in the row: host only, without scheme.
    var websiteDisplay: String {
        self.website.host() ?? ""
    }

    /// The website with the `from=app` marker, used when the settings
    /// open it in the browser. An external browser gets no other signal
    /// that the visit came from the app, so the site reads this parameter
    /// to show its voluntary donation prompt. In English, `lang=en` is added
    /// so the site shows the English prompt; German is the site default and
    /// needs no parameter. The markers are added only here; `website` itself
    /// stays clean for display and the legal notices.
    func websiteFromApp(english: Bool = false) -> URL {
        guard var components = URLComponents(url: self.website, resolvingAgainstBaseURL: false) else {
            return self.website
        }
        var items = [URLQueryItem(name: "from", value: "app")]
        if english { items.append(URLQueryItem(name: "lang", value: "en")) }
        components.queryItems = (components.queryItems ?? []) + items
        return components.url ?? self.website
    }

    /// ``websiteFromApp(english:)`` for the language the app is shown in.
    func websiteFromApp(in locale: Locale) -> URL {
        self.websiteFromApp(english: locale.language.languageCode?.identifier == "en")
    }
}

/// One license text shipped as an app resource (copied from the repo root
/// by the app target's Resources phase, so it never drifts from the file
/// the repository is licensed under).
struct LicenseDocument: Identifiable, Equatable {
    /// Path in the app bundle, identical to the one below the repo root for
    /// the files of `legal/`, else the name of the file.
    let fileName: String
    /// `Localizable.xcstrings` key of the row title.
    let titleKey: String
    /// Whether the wrapped lines of a paragraph are joined for the screen.
    /// Off for a text laid out in aligned columns, which joining would
    /// run together.
    var reflows = true

    var id: String {
        self.fileName
    }

    static let gpl = LicenseDocument(
        fileName: "GPL-3.0-or-later.txt",
        titleKey: "feat.settings.about.license.doc.gpl"
    )
    static let supplementalTerms = LicenseDocument(
        fileName: "SUPPLEMENTAL-TERMS.txt",
        titleKey: "feat.settings.about.license.doc.supplemental"
    )
    static let storeException = LicenseDocument(
        fileName: "LICENSE.STORE-EXCEPTION.md",
        titleKey: "feat.settings.about.license.doc.store_exception"
    )
    static let thirdPartyNotices = LicenseDocument(
        fileName: "THIRD-PARTY-NOTICES",
        titleKey: "feat.settings.about.license.doc.third_party",
        reflows: false
    )
    /// The texts in `legal/`. The app target copies the whole folder.
    static let components = [
        LicenseDocument(fileName: "legal/Apache-2.0.txt", titleKey: "feat.settings.about.license.doc.apache"),
        LicenseDocument(fileName: "legal/KaTeX-LICENSE.txt", titleKey: "feat.settings.about.license.doc.katex"),
        LicenseDocument(
            fileName: "legal/KaTeX-fonts-OFL.txt",
            titleKey: "feat.settings.about.license.doc.katex_fonts"
        ),
        LicenseDocument(fileName: "legal/Lato-OFL.txt", titleKey: "feat.settings.about.license.doc.lato")
    ]

    /// The bundled text, reflowed for the screen where ``reflows`` is set,
    /// or `nil` if the resource is missing.
    func text(in bundle: Bundle = .main) -> String? {
        guard let url = bundle.url(forResource: self.fileName, withExtension: nil),
              let raw = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return self.reflows ? Self.reflowed(raw) : raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The license files are wrapped at a fixed width; on a phone that gives
    /// ragged lines. Lines of a paragraph are joined so the text flows with
    /// the screen; blank lines and list items ("1.", "a)", "-", "*", "•")
    /// keep their breaks, Markdown heading marks go.
    static func reflowed(_ text: String) -> String {
        let paragraphs = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .split(whereSeparator: { $0.trimmingCharacters(in: .whitespaces).isEmpty })
        return paragraphs
            .map { lines in
                lines
                    .map { line in
                        line.trimmingCharacters(in: .whitespaces)
                            .replacingOccurrences(of: "^#+\\s+", with: "", options: .regularExpression)
                            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                    }
                    .filter { !$0.isEmpty }
                    .reduce(into: "") { out, line in
                        if out.isEmpty {
                            out = line
                        } else if line.range(of: "^(\\d+\\.|[a-z]\\)|[-*•])\\s", options: .regularExpression) != nil {
                            out += "\n" + line
                        } else {
                            out += " " + line
                        }
                    }
            }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }
}
