// LinkPolicyPropertyTests.swift
// StudIpCoreTests / Sanitization
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Seeded properties for every place that decides whether a URL from
// server content may be opened or fetched: ``ExternalLinkSanitizer`` (org
// links), ``BlubberMediaPolicy`` (chat images) and ``BlubberMarkup`` (chat
// bodies). The shared rule: nothing that is not https, carries
// credentials, or sits on a foreign host gets through – whatever the
// scheme's case, the subdomain depth, a look-alike host or an IP literal.

@testable import StudIpCore
import XCTest

final class LinkPolicyPropertyTests: StudIpTestCase {
    /// Institution hosts with their registrable domain, written down by
    /// hand from the Public Suffix List – the oracle the heuristic is
    /// checked against.
    private static let institutions: [(host: String, registrable: String)] = [
        ("studip.uni-x.de", "uni-x.de"),
        ("studip.tuwien.ac.at", "tuwien.ac.at"),
        ("vle.ox.ac.uk", "ox.ac.uk"),
        ("lms.monash.edu.au", "monash.edu.au"),
        ("elearning.uni-graz.at", "uni-graz.at"),
        ("studip.hs-x.gv.at", "hs-x.gv.at"),
        ("10.0.0.5", "10.0.0.5")
    ]

    // MARK: - ExternalLinkSanitizer

    func test_property_allowedLinksAreHttpsOnTheInstitutionsOwnDomain() {
        self.forAll(cases: 200) { rng, label in
            let institution = rng.pick(Self.institutions)
            let candidate = self.candidate(for: institution, using: &rng)
            guard let url = URL(string: candidate.url) else { return }

            let allowed = ExternalLinkSanitizer.isAllowed(url, forOrgHost: institution.host)
            let host = url.host?.lowercased() ?? ""
            let onDomain = host == institution.registrable || host.hasSuffix("." + institution.registrable)
            let clean = url.scheme?.lowercased() == "https" && url.user == nil && url.password == nil
            if allowed {
                XCTAssertTrue(clean && onDomain, "\(label): \(candidate.url) allowed for \(institution.host)")
            }
            // Not vacuous: a clean link on the institution's domain passes.
            if candidate.sameInstitution, clean {
                XCTAssertTrue(allowed, "\(label): \(candidate.url) rejected for \(institution.host)")
            }
            XCTAssertEqual(
                ExternalLinkSanitizer.sanitize(url, forOrgHost: institution.host) != nil,
                allowed,
                label
            )
        }
    }

    func test_property_isSafeMeansHttpsWithoutCredentials() {
        self.forAll(cases: 150) { rng, label in
            let candidate = self.candidate(for: rng.pick(Self.institutions), using: &rng)
            guard let url = URL(string: candidate.url), ExternalLinkSanitizer.isSafe(url) else { return }
            XCTAssertEqual(url.scheme?.lowercased(), "https", label)
            XCTAssertNil(url.user, label)
            XCTAssertNil(url.password, label)
            XCTAssertFalse(url.host?.isEmpty ?? true, label)
        }
    }

    func test_registrableDomain_respectsMultiLabelPublicSuffixes() {
        for (host, registrable) in Self.institutions {
            XCTAssertEqual(ExternalLinkSanitizer.registrableDomain(of: host), registrable, host)
        }
        XCTAssertFalse(self.isAllowed("https://evil.ac.at/", org: "studip.tuwien.ac.at"))
        XCTAssertFalse(self.isAllowed("https://phish.co.uk/", org: "vle.ox.ac.uk"))
        XCTAssertFalse(self.isAllowed("https://192.168.0.5/", org: "10.0.0.5"))
        XCTAssertTrue(self.isAllowed("https://tiss.tuwien.ac.at/", org: "studip.tuwien.ac.at"))
    }

    // MARK: - BlubberMediaPolicy

    func test_property_loadableImagesAreHttpsOnExactlyTheAllowedHost() {
        self.forAll(cases: 200) { rng, label in
            let institution = rng.pick(Self.institutions)
            let candidate = self.candidate(for: institution, using: &rng)
            guard let url = URL(string: candidate.url) else { return }

            if BlubberMediaPolicy.isLoadable(url, allowedHost: institution.host) {
                XCTAssertEqual(url.scheme?.lowercased(), "https", label)
                XCTAssertEqual(url.host?.lowercased(), institution.host, label)
                XCTAssertNil(url.user, label)
                XCTAssertNil(url.password, label)
            }
        }
        let own = URL(string: "https://studip.uni-x.de/pictures/a.png")
        XCTAssertTrue(own.map { BlubberMediaPolicy.isLoadable($0, allowedHost: "STUDIP.uni-x.de") } ?? false)
    }

    /// The sources found in a sanitized chat body are exactly the https
    /// `src` values of its `<img>` tags, in order, unique, at most four –
    /// never a `data-src`, a link target or any other scheme.
    func test_property_imageSourcesAreTheHttpsSrcValuesOfImgTags() {
        self.forAll(cases: 150) { rng, label in
            var html = ""
            var srcValues: [String] = []
            for _ in 0 ..< Int.random(in: 0 ... 8, using: &rng) {
                let value = rng.pick(Self.imageValues)
                switch Int.random(in: 0 ..< 5, using: &rng) {
                case 0:
                    html += "<img src=\"\(value)\">"
                    srcValues.append(value)
                case 1:
                    html += "<IMG alt='x' SRC='\(value)'/>"
                    srcValues.append(value)
                case 2: html += "<img data-src=\"\(value)\" alt=\"decoy\">"
                case 3: html += "<a href=\"\(value)\">link</a>"
                default: html += rng.pick(["Hallo ", "<p>", "</p>", "&amp;", "<br>"])
                }
            }
            let body = BlubberMarkup.body(fromContentHtml: "<div class=\"formatted-content ck-content\">\(html)</div>")
            let found = BlubberMediaPolicy.imageSources(inHtml: body ?? "")

            var expected: [URL] = []
            for value in srcValues {
                let raw = value.replacingOccurrences(of: "&amp;", with: "&")
                guard let url = URL(string: raw), url.scheme?.lowercased() == "https", !expected.contains(url) else {
                    continue
                }
                if expected.count < BlubberMediaPolicy.maxImagesPerMessage { expected.append(url) }
            }
            XCTAssertEqual(found, expected, "\(label)\n\(html)\n\(body ?? "nil")")
        }
    }

    /// Hostile 200 KB bodies: unterminated tags, runs of `<img`, an open
    /// class attribute. Every scan is bounded by `<`/`>`, so each call stays
    /// far inside the budget instead of scanning to the end once per tag.
    func test_imageSourcesAndMarkup_stayFastOnHostileInput() {
        let size = 200 * 1_024
        let hostile = [
            String(repeating: "<img ", count: size / 5),
            String(repeating: "<img src=\"", count: size / 10),
            String(repeating: "<img a=b ", count: size / 9),
            "<div class=\"formatted-content" + String(repeating: "x", count: size),
            "<div class=\"formatted-content\">" + String(repeating: "<div>", count: size / 5)
        ]
        for input in hostile {
            let sources = self.fastestRun(repeats: 1) { _ = BlubberMediaPolicy.imageSources(inHtml: input) }
            let markup = self.fastestRun(repeats: 1) { _ = BlubberMarkup.body(fromContentHtml: input) }
            XCTAssertLessThan(sources, 2, "imageSources: \(input.prefix(30))")
            XCTAssertLessThan(markup, 4, "BlubberMarkup.body: \(input.prefix(30))")
        }
    }

    private static let imageValues = [
        "https://studip.uni-x.de/a.png", "https://studip.uni-x.de/b.png?x=1&amp;y=2",
        "HTTPS://studip.uni-x.de/c.png", "https://tracker.example/pixel.gif", "http://studip.uni-x.de/d.png",
        "javascript:alert(1)", "java&#115;cript:alert(1)", "studapp://deep/link", "tel:0123",
        "data:image/png;base64,AA",
        "https://studip.uni-x.de/a.png"
    ]

    // MARK: - BlubberMarkup

    func test_property_blubberBodyIsSafeAndIndependentOfTheWrapper() {
        self.forAll(cases: 120) { rng, label in
            let inner = HtmlFuzzer.document(using: &rng)
            let wrapped = "<div class=\"formatted-content ck-content\">\(inner)</div>"
            let body = BlubberMarkup.body(fromContentHtml: wrapped)

            XCTAssertEqual(body, BlubberMarkup.body(fromContentHtml: inner), label)
            guard let body else {
                XCTAssertTrue(inner.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, label)
                return
            }
            XCTAssertEqual(BrowserTokenOracle.violations(in: body), [], "\(label): \(body)")
            XCTAssertEqual(HtmlBodySanitizer.sanitize(body), body, label)
        }
    }

    // MARK: - Generator

    private struct Candidate {
        let url: String
        /// Host is the institution's own registrable domain or below it.
        let sameInstitution: Bool
    }

    private func candidate(for institution: (host: String, registrable: String), using rng: inout SeededGenerator)
        -> Candidate {
        let registrable = institution.registrable
        let isIP = registrable.allSatisfy { $0.isNumber || $0 == "." }
        let suffix = registrable.split(separator: ".").dropFirst().joined(separator: ".")
        let label = rng.pick(["www", "qis", "evil", "a1", "studip", "mensa"])
        let hosts: [(String, Bool)] = [
            (institution.host, true),
            (isIP ? registrable : "\(label).\(registrable)", true),
            (isIP ? registrable : "\(label).\(label).\(registrable)", true),
            (rng.randomCase(institution.host), true),
            (isIP ? "10.0.0.6" : "\(label).\(suffix)", false),
            ("\(registrable).evil.example", false),
            ("evil-\(registrable)", false),
            ("x\(registrable)", false),
            ("192.168.0.5", false),
            ("\(label).example.com", false)
        ]
        let (host, same) = rng.pick(hosts)
        let scheme = rng.pick(["https", "https", "https", "HTTPS", "http", "javascript", "ftp", "studapp", "data"])
        let credentials = rng.chance(0.15) ? rng.pick(["user:pw@", "user@", "\(institution.host)@"]) : ""
        let port = rng.chance(0.1) ? ":8443" : ""
        let path = rng.pick(["", "/", "/campus?x=1", "/a/b#frag", "/%2e%2e/"])
        return Candidate(url: "\(scheme)://\(credentials)\(host)\(port)\(path)", sameInstitution: same)
    }

    private func isAllowed(_ string: String, org: String) -> Bool {
        URL(string: string).map { ExternalLinkSanitizer.isAllowed($0, forOrgHost: org) } ?? false
    }
}
