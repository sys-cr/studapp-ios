//
//  ConnectLinkTests.swift
//  StudIpCoreTests / Connect
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Every shared test vector of the connect-link contract, plus the rules
//  the vectors leave implicit.
//

@testable import StudIpCore
import XCTest

final class ConnectLinkTests: StudIpTestCase {
    private struct Vectors: Decodable {
        let reasons: [String]
        let vectors: [Vector]
    }

    private struct Vector: Decodable {
        let name: String
        let kind: String
        let build: String
        let input: String
        let valid: Bool
        let host: String?
        let port: Int?
        let path: String?
        let code: String?
        let reason: String?
    }

    private func vectors() throws -> Vectors {
        guard let url = Bundle.module.url(forResource: "connect-link", withExtension: "json", subdirectory: "Contract")
        else { throw MissingFixture(name: "Contract/connect-link") }
        return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
    }

    func test_contractVectors() throws {
        let fixture = try self.vectors()
        XCTAssertGreaterThan(fixture.vectors.count, 40)
        for vector in fixture.vectors {
            let debug = vector.build == "debug"
            let result = vector.kind == "connect"
                ? ConnectLink.parseConnectLink(vector.input, allowLoopback: debug)
                : ConnectLink.parseLandingURL(vector.input, allowLoopback: debug)
            // The dispatcher must reach the same verdict as the parser for the kind.
            XCTAssertEqual(ConnectLink.parse(vector.input, allowLoopback: debug), result, vector.name)
            switch result {
            case let .success(request):
                XCTAssertTrue(vector.valid, "\(vector.name): accepted, expected \(vector.reason ?? "?")")
                XCTAssertEqual(request.address.host, vector.host, vector.name)
                XCTAssertEqual(request.address.port, vector.port, vector.name)
                // Left out in a vector: the root, the empty base path.
                XCTAssertEqual(request.address.basePath, vector.path ?? "", vector.name)
                XCTAssertEqual(request.code?.value, vector.code, vector.name)
            case let .failure(reason):
                XCTAssertFalse(vector.valid, "\(vector.name): rejected with \(reason)")
                XCTAssertEqual(reason.rawValue, vector.reason, vector.name)
            }
        }
    }

    func test_everyContractReasonIsKnown() throws {
        let reasons = try self.vectors().reasons
        XCTAssertEqual(Set(reasons.compactMap(ConnectLinkRejection.init(rawValue:))).count, reasons.count)
    }

    func test_debugVectorsAreRejectedInRelease() throws {
        for vector in try self.vectors().vectors where vector.build == "debug" && vector.valid {
            XCTAssertThrowsError(try ConnectLink.parse(vector.input, allowLoopback: false).get(), vector.name)
        }
    }

    func test_systemUrlWithEmptyAuthority_isTheWrittenLink() throws {
        let url =
            try XCTUnwrap(URL(string: "de.studapp2.open:///connect?host=localhost%3A8032&p=7K2M9QX4T8WZ3RBN6FJ5HCDV0A"))
        let request = try ConnectLink.parse(url, allowLoopback: true).get()
        XCTAssertEqual(request.address.authority, "localhost:8032")
        XCTAssertEqual(request.code?.value, "7K2M9QX4T8WZ3RBN6FJ5HCDV0A")
        let withHost = try XCTUnwrap(URL(string: "de.studapp2.open://connect?host=studip.example.org"))
        XCTAssertEqual(ConnectLink.parse(withHost, allowLoopback: false), .failure(.authority))
        let written = try XCTUnwrap(URL(string: "de.studapp2.open:/connect?host=studip.example.org"))
        XCTAssertEqual(try ConnectLink.parse(written, allowLoopback: false).get().address.host, "studip.example.org")
    }

    func test_fragmentOfConnectLink_isIgnored() throws {
        let request = try ConnectLink.parse("de.studapp2.open:/connect?host=studip.example.org#x", allowLoopback: false)
            .get()
        XCTAssertEqual(request.address.authority, "studip.example.org")
    }

    func test_emptyHost_isRejected() {
        XCTAssertEqual(
            ConnectLink.parse("de.studapp2.open:/connect?host=", allowLoopback: true),
            .failure(.host)
        )
    }

    func test_landingPage_withoutPInFragment_isRejected() {
        XCTAssertEqual(
            ConnectLink.parse("https://studip.example.org/plugins.php/appconnect/get#x=1", allowLoopback: false),
            .failure(.code)
        )
    }

    func test_loopbackPortOutOfRange_isRejected() {
        XCTAssertEqual(
            ConnectLink.parse("de.studapp2.open:/connect?host=localhost%3A0", allowLoopback: true),
            .failure(.port)
        )
        XCTAssertEqual(
            ConnectLink.parse("de.studapp2.open:/connect?host=localhost%3A70000", allowLoopback: true),
            .failure(.port)
        )
    }

    func test_arbitraryText_isRejected() {
        for input in ["", "hello", "studip.example.org", "mailto:a@b.de", "https://"] {
            XCTAssertThrowsError(try ConnectLink.parse(input, allowLoopback: true).get(), input)
        }
    }

    func test_pairingCode_hidesItsValue() throws {
        let code = try XCTUnwrap(PairingCode("7K2M9QX4T8WZ3RBN6FJ5HCDV0A"))
        XCTAssertFalse(String(describing: code).contains(code.value))
        XCTAssertFalse(String(reflecting: code).contains(code.value))
    }

    func test_pairingCode_rejectsNonAsciiOfTheRightByteLength() {
        XCTAssertNil(PairingCode("ÄK2M9QX4T8WZ3RBN6FJ5HCDV0"))
        XCTAssertNil(PairingCode("7K2M9QX4T8WZ3RBN6FJ5HCDV0 "))
        XCTAssertNil(PairingCode("7K2M9QX4T8WZ3RBN6FJ5HCDV0L"))
        XCTAssertNil(PairingCode("7K2M9QX4T8WZ3RBN6FJ5HCDV0O"))
    }

    func test_address_urls() throws {
        let remote = try InstanceAddress(authority: "studip.example.org", allowLoopback: false)
        XCTAssertEqual(remote.baseURL.absoluteString, "https://studip.example.org")
        XCTAssertEqual(
            remote.discoveryURL.absoluteString,
            "https://studip.example.org/jsonapi.php/v1/app-connect/discovery"
        )
        let local = try InstanceAddress(authority: "localhost:8032", allowLoopback: true)
        XCTAssertEqual(local.authority, "localhost:8032")
        XCTAssertEqual(local.baseURL.absoluteString, "http://localhost:8032")
        XCTAssertTrue(local.isLoopback)
    }

    func test_addressBelowAPath_urlsAndId() throws {
        let address = try InstanceAddress(authority: "example.org", basePath: "/studip", allowLoopback: false)
        XCTAssertEqual(address.baseURL.absoluteString, "https://example.org/studip")
        XCTAssertEqual(
            address.discoveryURL.absoluteString,
            "https://example.org/studip/jsonapi.php/v1/app-connect/discovery"
        )
        XCTAssertEqual(address.authority, "example.org")
        XCTAssertEqual(address.id, "example.org/studip")
        XCTAssertEqual(try InstanceAddress(id: address.id, allowLoopback: false), address)

        let nested = try InstanceAddress(authority: "localhost:8032", basePath: "/lehre/Stud.IP_6", allowLoopback: true)
        XCTAssertEqual(nested.baseURL.absoluteString, "http://localhost:8032/lehre/Stud.IP_6")
        XCTAssertEqual(nested.id, "localhost:8032/lehre/Stud.IP_6")
        XCTAssertEqual(try InstanceAddress(id: nested.id, allowLoopback: true), nested)
    }

    func test_rootAddress_keepsItsId() throws {
        let root = try InstanceAddress(authority: "studip.example.org", allowLoopback: false)
        XCTAssertEqual(root.basePath, "")
        XCTAssertEqual(root.id, "studip.example.org")
        XCTAssertEqual(root.id, root.authority)
        XCTAssertEqual(try InstanceAddress(id: "studip.example.org", allowLoopback: false), root)
        XCTAssertEqual(try InstanceAddress(id: "localhost:8032", allowLoopback: true).id, "localhost:8032")
        // Another base path on the same host is another site.
        XCTAssertNotEqual(try InstanceAddress(id: "studip.example.org/studip", allowLoopback: false), root)
    }

    func test_basePathRules() {
        for path in [
            "/a",
            "/studip",
            "/lehre/Stud.IP_6",
            "/a~b/c-d",
            "/" + String(repeating: "a", count: 63),
            String(repeating: "/a", count: 8)
        ] {
            XCTAssertTrue(InstanceAddress.isBasePath(path), path)
        }
        for path in [
            "",
            "/",
            "studip",
            "/studip/",
            "//a",
            "/a//b",
            "/.",
            "/..",
            "/a/../b",
            "/stud ip",
            "/stud%20ip",
            "/ü",
            "/a?b",
            "/a#b",
            "/" + String(repeating: "a", count: 64),
            String(repeating: "/a", count: 9),
            String(repeating: "/" + String(repeating: "a", count: 49), count: 4) + "/b"
        ] {
            XCTAssertFalse(InstanceAddress.isBasePath(path), path)
        }
        XCTAssertThrowsError(try InstanceAddress(id: "example.org/", allowLoopback: false))
        XCTAssertThrowsError(try InstanceAddress(id: "example.org/studip/", allowLoopback: false))
        XCTAssertThrowsError(try InstanceAddress(id: "/studip", allowLoopback: false))
    }

    func test_address_labelRules() {
        XCTAssertTrue(InstanceAddress.isDnsName("a.b"))
        XCTAssertTrue(InstanceAddress.isDnsName("a-1.example.org"))
        XCTAssertFalse(InstanceAddress.isDnsName("a-.example.org"))
        XCTAssertFalse(InstanceAddress.isDnsName("a..example.org"))
        XCTAssertFalse(InstanceAddress.isDnsName("a_b.example.org"))
        XCTAssertFalse(InstanceAddress.isDnsName(String(repeating: "a", count: 64) + ".org"))
        XCTAssertTrue(InstanceAddress.isDnsName(String(repeating: "a", count: 63) + ".org"))
        XCTAssertFalse(InstanceAddress.isDnsName("1.2.3.4"))
        XCTAssertTrue(InstanceAddress.isDnsName("1.2.3.example"))
    }
}
