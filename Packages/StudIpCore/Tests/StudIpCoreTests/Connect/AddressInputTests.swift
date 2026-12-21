//
//  AddressInputTests.swift
//  StudIpCoreTests / Connect
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Typed addresses, and a fuzz run over links and landing page URLs: no
//  input may crash the parser, and whatever it accepts obeys the host and
//  code rules.
//

@testable import StudIpCore
import XCTest

final class AddressInputTests: StudIpTestCase {
    func test_typedForms_areNormalised() throws {
        for text in [
            "studip.example.org", " StudIP.Example.org ", "https://studip.example.org",
            "https://studip.example.org/", "HTTPS://STUDIP.EXAMPLE.ORG/\n"
        ] {
            let request = try AddressInput.parse(text, allowLoopback: false).get()
            XCTAssertEqual(request.address.authority, "studip.example.org", text)
            XCTAssertNil(request.code)
        }
    }

    func test_pastedLandingUrl_keepsTheCode() throws {
        let request = try AddressInput.parse(
            "https://studip.example.org/plugins.php/appconnect/get#p=7K2M9QX4T8WZ3RBN6FJ5HCDV0A",
            allowLoopback: false
        ).get()
        XCTAssertEqual(request.code?.value, "7K2M9QX4T8WZ3RBN6FJ5HCDV0A")
    }

    func test_pastedConnectLink_isParsedAsLink() throws {
        let request = try AddressInput.parse("de.studapp2.open:/connect?host=studip.example.org", allowLoopback: false)
            .get()
        XCTAssertEqual(request.address.host, "studip.example.org")
    }

    func test_plainHttp_onlyForTheLocalInstance() throws {
        XCTAssertEqual(AddressInput.parse("http://studip.example.org", allowLoopback: true), .failure(.scheme))
        let local = try AddressInput.parse("http://localhost:8032", allowLoopback: true).get()
        XCTAssertEqual(local.address.authority, "localhost:8032")
        XCTAssertEqual(AddressInput.parse("localhost:8032", allowLoopback: false), .failure(.loopback))
    }

    func test_typedBasePath_isKeptWithItsCase() throws {
        for text in [
            "example.org/studip", "https://example.org/studip/", " HTTPS://Example.ORG/studip\n", "example.org/studip/"
        ] {
            let request = try AddressInput.parse(text, allowLoopback: false).get()
            XCTAssertEqual(request.address.host, "example.org", text)
            XCTAssertEqual(request.address.basePath, "/studip", text)
            XCTAssertEqual(request.address.id, "example.org/studip", text)
        }
        let nested = try AddressInput.parse("https://example.org/Lehre/StudIP", allowLoopback: false).get()
        XCTAssertEqual(nested.address.basePath, "/Lehre/StudIP")
        let local = try AddressInput.parse("http://localhost:8032/studip/", allowLoopback: true).get()
        XCTAssertEqual(local.address.id, "localhost:8032/studip")
    }

    func test_pastedLandingUrlBelowAPath_keepsPathAndCode() throws {
        let request = try AddressInput.parse(
            "https://example.org/studip/plugins.php/appconnect/get#p=7K2M9QX4T8WZ3RBN6FJ5HCDV0A",
            allowLoopback: false
        ).get()
        XCTAssertEqual(request.address.id, "example.org/studip")
        XCTAssertEqual(request.code?.value, "7K2M9QX4T8WZ3RBN6FJ5HCDV0A")
    }

    func test_pastedPageAddress_becomesHostAndBasePath() throws {
        for (text, id) in [
            ("https://example.org/studip/dispatch.php/start", "example.org/studip"),
            ("https://example.org/studip/dispatch.php/course/details?sem_id=1&x=/y.php#top", "example.org/studip"),
            ("https://Example.org/Lehre/StudIP/index.php?again=yes", "example.org/Lehre/StudIP"),
            ("https://example.org/dispatch.php/start", "example.org"),
            ("example.org/index.PHP#login", "example.org")
        ] {
            let request = try AddressInput.parse(text, allowLoopback: false).get()
            XCTAssertEqual(request.address.id, id, text)
            XCTAssertNil(request.code)
        }
        // Only the path names a page, and what is left still obeys the rules.
        for text in ["example.org/studip?next=/index.php", "example.org/a/../b/index.php"] {
            XCTAssertEqual(AddressInput.parse(text, allowLoopback: false), .failure(.basePath), text)
        }
        XCTAssertEqual(AddressInput.parse("http://example.org/index.php", allowLoopback: false), .failure(.scheme))
    }

    func test_brokenBasePath_isRejected() {
        for text in [
            "example.org//",
            "example.org/studip//",
            "example.org/a/../b",
            "example.org/stud ip",
            "example.org/stud%20ip",
            "example.org/studip?x=1"
        ] {
            XCTAssertEqual(AddressInput.parse(text, allowLoopback: false), .failure(.basePath), text)
        }
    }

    func test_pathsAndJunk_areRejected() {
        for text in ["", "studip", "/studip", "ftp://studip.example.org", "münchen.example.org"] {
            XCTAssertThrowsError(try AddressInput.parse(text, allowLoopback: false).get(), text)
        }
    }

    func test_fuzz_acceptedLinksObeyTheRules() {
        let pieces = [
            "de.studapp2.open:", "/connect", "?", "&", "=", "host", "p", "%3A", "%2F", "%40", "#", "https://",
            "http://", "/plugins.php/appconnect/get", "studip.example.org", "localhost", "127.0.0.1", ":8032",
            "7K2M9QX4T8WZ3RBN6FJ5HCDV0A", "7k2m9qx4", "ü", "-", ".", "//", " ", "%", "[::1]", "xn--mnchen-3ya",
            "path", "/studip", "%2Fstudip", "..", "%20"
        ]
        forAll(cases: 400) { generator, label in
            var input = ""
            for _ in 0 ..< Int.random(in: 1 ... 9, using: &generator) {
                input += generator.pick(pieces)
            }
            let allowLoopback = generator.chance(0.5)
            guard case let .success(request) = ConnectLink.parse(input, allowLoopback: allowLoopback) else { return }
            let address = request.address
            XCTAssertNil(
                InstanceAddress.rejection(host: address.host, port: address.port, allowLoopback: allowLoopback),
                label
            )
            if let code = request.code {
                XCTAssertEqual(code.value.count, PairingCode.length, label)
                XCTAssertEqual(code.value, code.value.uppercased(), label)
            }
            if allowLoopback == false { XCTAssertFalse(address.isLoopback, label) }
            XCTAssertTrue(address.basePath.isEmpty || InstanceAddress.isBasePath(address.basePath), label)
        }
    }
}
