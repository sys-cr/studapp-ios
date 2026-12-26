//
//  ProjectAttributionTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Pins the app's legal notices that SUPPLEMENTAL-TERMS.txt asks to keep:
//  the central constant names author, copyright year, website and
//  license, the About rows show exactly that constant, the notice sentence
//  below them carries attribution, license, the right to convey and the
//  absence of warranty in both languages, and the license texts and
//  third-party notices the rows open are bundled with the app.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class ProjectAttributionTests: XCTestCase {
    private let attribution = ProjectAttribution.current

    func test_constant_namesAuthorYearWebsiteAndLicense() {
        XCTAssertEqual(self.attribution.author, "Bodo Steffen")
        XCTAssertEqual(self.attribution.copyrightYear, "2026")
        XCTAssertEqual(self.attribution.website.absoluteString, "https://studapp2.de")
        XCTAssertEqual(self.attribution.websiteDisplay, "studapp2.de")
        XCTAssertEqual(self.attribution.licenseIdentifier, "GPL-3.0-or-later")
    }

    func test_websiteFromApp_appendsTheMarkerButLeavesTheConstantClean() {
        XCTAssertEqual(self.attribution.websiteFromApp().absoluteString, "https://studapp2.de?from=app")
        XCTAssertEqual(
            self.attribution.websiteFromApp(english: true).absoluteString,
            "https://studapp2.de?from=app&lang=en"
        )
        XCTAssertEqual(self.attribution.website.absoluteString, "https://studapp2.de")
    }

    func test_websiteFromApp_followsTheAppLanguage() {
        for (identifier, expected) in [("de_DE", "?from=app"), ("en_GB", "?from=app&lang=en")] {
            let url = self.attribution.websiteFromApp(in: Locale(identifier: identifier))
            XCTAssertEqual(url.absoluteString, "https://studapp2.de" + expected)
        }
    }

    /// A type missing from the order would drop its tile without a trace.
    func test_quickAccessOrder_namesEveryLinkTypeOnce() {
        let order = ExternalLinkType.quickAccessBeforeSupport + ExternalLinkType.quickAccessAfterSupport
        XCTAssertEqual(order.count, ExternalLinkType.allCases.count)
        XCTAssertEqual(Set(order), Set(ExternalLinkType.allCases))
    }

    func test_constant_listsTheLicenseTextsAndTheThirdPartyNotices() {
        XCTAssertEqual(
            self.attribution.documents.map(\.fileName),
            [
                "GPL-3.0-or-later.txt", "SUPPLEMENTAL-TERMS.txt", "LICENSE.STORE-EXCEPTION.md", "THIRD-PARTY-NOTICES",
                "legal/Apache-2.0.txt", "legal/KaTeX-LICENSE.txt", "legal/KaTeX-fonts-OFL.txt", "legal/Lato-OFL.txt"
            ]
        )
    }

    /// A text added to `legal/` ships with the app; it needs a row as well,
    /// and the notices have to name it.
    func test_everyTextOfTheLegalFolder_isShownAndNamedInTheNotices() throws {
        let folder = try XCTUnwrap(Bundle.main.url(forResource: "legal", withExtension: nil), "legal/ not bundled")
        let bundled = try FileManager.default.contentsOfDirectory(atPath: folder.path).map { "legal/\($0)" }
        XCTAssertFalse(bundled.isEmpty)
        XCTAssertEqual(Set(bundled), Set(LicenseDocument.components.map(\.fileName)))

        let notices = try XCTUnwrap(LicenseDocument.thirdPartyNotices.text())
        for path in bundled {
            XCTAssertTrue(notices.contains(path), path)
        }
    }

    func test_thirdPartyNotices_areBundledWithTheirLayout() throws {
        let text = try XCTUnwrap(
            LicenseDocument.thirdPartyNotices.text(),
            "THIRD-PARTY-NOTICES missing from the app bundle"
        )
        XCTAssertTrue(text.hasPrefix("THIRD-PARTY NOTICES"))
        XCTAssertTrue(text.contains("AppAuth"))
        XCTAssertTrue(text.contains("\n  License:  Apache License 2.0"), "aligned columns keep their line breaks")
    }

    func test_aboutRows_showTheCentralConstant() {
        XCTAssertEqual(AboutAttributionRows().attribution, .current)
    }

    func test_licenseTexts_areBundledAndReadable() throws {
        for document in self.attribution.documents {
            let text = try XCTUnwrap(document.text(), "\(document.fileName) missing from the app bundle")
            XCTAssertFalse(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, document.fileName)
        }
    }

    func test_supplementalTerms_carryTheSection7Attribution() throws {
        let text = try XCTUnwrap(LicenseDocument.supplementalTerms.text())
        XCTAssertTrue(text.hasPrefix("Additional Terms under Section 7"))
        XCTAssertTrue(text.contains("Author attribution (Section 7(b))"))
        XCTAssertTrue(text.contains("\"Stud.App by Bodo Steffen\""))
        XCTAssertTrue(text.contains("Origin and modified versions (Section 7(c))"))
        XCTAssertTrue(text.contains("Names and marks (Sections 7(d) and 7(e))"))
        XCTAssertTrue(text.contains("Severability."))
        XCTAssertFalse(text.contains("Attribution and Source Notice"), "no interface requirement")
        XCTAssertFalse(text.contains("github.com"), "no source link requirement")
    }

    func test_supplementalTerms_keepEachNumberedTermAsItsOwnParagraph() throws {
        let paragraphs = try XCTUnwrap(LicenseDocument.supplementalTerms.text()).components(separatedBy: "\n\n")
        for number in 1 ... 5 {
            XCTAssertEqual(paragraphs.count(where: { $0.hasPrefix("\(number). ") }), 1, "term \(number)")
        }
        XCTAssertFalse(paragraphs.contains { $0.contains("\n") }, "wrapped lines flow together")
    }

    func test_aboutNotice_usesTheCentralConstant() {
        // LocalizedStringKey compares its arguments by identity, so the key
        // and the values are read from its description instead.
        let notice = String(describing: AboutAttributionRows.legalNotice())
        XCTAssertTrue(notice.contains("\"feat.settings.about.notice %@ %@\""), notice)
        XCTAssertTrue(notice.contains("\"\(self.attribution.author)\""), notice)
        XCTAssertTrue(notice.contains("\"\(self.attribution.copyrightYear)\""), notice)
    }

    func test_aboutNotice_isCompleteInGerman() throws {
        let notice = try Self.notice("de")
        XCTAssertEqual(
            notice,
            "Stud.App von Bodo Steffen (© 2026) ist freie Software unter der GNU GPL 3.0 oder neuer mit "
                + "Zusatzbedingungen nach Abschnitt 7. Du darfst sie unter diesen Bedingungen weitergeben "
                + "und verändern; eine Gewährleistung gibt es nicht."
        )
    }

    func test_aboutNotice_isCompleteInEnglish() throws {
        let notice = try Self.notice("en")
        XCTAssertEqual(
            notice,
            "Stud.App by Bodo Steffen (© 2026) is free software under the GNU GPL 3.0 or later with "
                + "additional terms under section 7. You may redistribute and modify it under these terms; "
                + "there is no warranty."
        )
    }

    func test_gplText_isVersion3() throws {
        let text = try XCTUnwrap(LicenseDocument.gpl.text())
        XCTAssertTrue(text.contains("GNU GENERAL PUBLIC LICENSE"))
        XCTAssertTrue(text.contains("Version 3, 29 June 2007"))
    }

    func test_wrappedLinesOfAParagraph_flowTogether() {
        let text = "# Additional permission\n\nThe copyright holders give you\npermission to convey this program.\n"
            + "\n  1.    Attribution: shown\n  in the interface.\n  a) first\n  b) second\n"
        XCTAssertEqual(
            LicenseDocument.reflowed(text),
            "Additional permission\n\nThe copyright holders give you permission to convey this program.\n\n"
                + "1. Attribution: shown in the interface.\na) first\nb) second"
        )
    }

    func test_storeException_hasNoHardWrapsInsideItsParagraph() throws {
        let text = try XCTUnwrap(LicenseDocument.storeException.text())
        XCTAssertFalse(text.hasPrefix("#"))
        XCTAssertEqual(text.components(separatedBy: "\n\n").count, 3)
        XCTAssertFalse(text.components(separatedBy: "\n\n").contains { $0.contains("\n") })
    }

    func test_missingResource_yieldsNil() {
        let absent = LicenseDocument(fileName: "NO-SUCH-FILE.txt", titleKey: "x")
        XCTAssertNil(absent.text())
    }

    /// The notice sentence as the About group renders it in `language`.
    private static func notice(_ language: String) throws -> String {
        let bundle = Bundle(for: AppDependencies.self)
        let path = try XCTUnwrap(
            bundle.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: language),
            "No \(language) string table in the app bundle"
        )
        let table = try XCTUnwrap(NSDictionary(contentsOfFile: path) as? [String: String])
        let format = try XCTUnwrap(table["feat.settings.about.notice %@ %@"], "notice missing in \(language)")
        let attribution = ProjectAttribution.current
        return String(format: format, attribution.author, attribution.copyrightYear)
    }

    func test_licenseTitleKeys_areLocalized() {
        for document in self.attribution.documents {
            let resolved = Bundle.main.localizedString(forKey: document.titleKey, value: nil, table: nil)
            XCTAssertNotEqual(resolved, document.titleKey, "\(document.titleKey) has no translation")
        }
    }
}
