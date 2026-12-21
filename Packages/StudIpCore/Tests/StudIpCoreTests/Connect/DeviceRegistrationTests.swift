//
//  DeviceRegistrationTests.swift
//  StudIpCoreTests / Connect
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Registration after a browser sign-in: the JSON:API document the plugin
//  expects, success on 201 and 409, retries only where they can help.
//

@testable import StudIpCore
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

final class DeviceRegistrationTests: StudIpTestCase {
    private let device = DeviceIdentity(deviceId: "6F1C2B4A-8D3E-4F5A-9B7C-0D1E2F3A4B5C", name: "iPhone")

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    private func client() -> JsonApiClient {
        JsonApiClient(
            baseURL: URL(string: "https://studip.example.org/jsonapi.php/v1/")!,
            tokenProvider: { "token" },
            session: MockURLProtocol.makeSession()
        )
    }

    private static func respond(_ statuses: [Int]) {
        let remaining = LockedValue(statuses)
        MockURLProtocol.handler = { request in
            var status = 500
            remaining.mutate { if $0.isEmpty == false { status = $0.removeFirst() } }
            let body = status == 201
                ? #"{"data":{"type":"app-connect-devices","id":"x","attributes":{"device-id":"x"}}}"#
                : #"{"errors":[{"status":"\#(status)","code":"c","title":"t"}]}"#
            return (MockURLProtocol.jsonApiResponse(url: request.url!, status: status), Data(body.utf8))
        }
    }

    func test_created_sendsTheDeviceDocument() async throws {
        Self.respond([201])
        try await DeviceRegistration.register(self.device, with: self.client(), pause: .zero)

        let request = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://studip.example.org/jsonapi.php/v1/app-connect/devices")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer token")
        let body = try XCTUnwrap(request.httpBody ?? request.httpBodyStream.map(Self.read))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let data = try XCTUnwrap(json["data"] as? [String: Any])
        XCTAssertEqual(data["type"] as? String, "app-connect-devices")
        let attributes = try XCTUnwrap(data["attributes"] as? [String: String])
        XCTAssertEqual(attributes, [
            "device-id": "6f1c2b4a-8d3e-4f5a-9b7c-0d1e2f3a4b5c",
            "device-name": "iPhone",
            "platform": "ios"
        ])
    }

    func test_alreadyRegistered_isSuccess() async throws {
        Self.respond([409])
        try await DeviceRegistration.register(self.device, with: self.client(), pause: .zero)
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 1)
    }

    func test_serverErrors_areRetried() async throws {
        Self.respond([503, 500, 201])
        try await DeviceRegistration.register(self.device, with: self.client(), attempts: 3, pause: .zero)
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 3)
    }

    func test_serverErrorsOnEveryAttempt_areUnreachable() async {
        Self.respond([503, 503, 503])
        await self.assertRegistration(fails: .unreachable)
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 3)
    }

    func test_permanentRefusal_isNotRetried() async {
        for status in [403, 422, 401] {
            MockURLProtocol.reset()
            Self.respond([status, 201])
            await self.assertRegistration(fails: .rejected(status: status))
            XCTAssertEqual(MockURLProtocol.recordedRequests.count, 1, "\(status)")
        }
    }

    func test_refusedAppAccess_namesTheReason_withoutARetry() async {
        for (code, refusal) in [
            ("app-connect-access-blocked", AccessRefusal.blocked), ("app-connect-access-privileged", .privileged)
        ] {
            MockURLProtocol.reset()
            MockURLProtocol.handler = { request in
                let body = #"{"errors":[{"status":"403","code":"\#(code)"}]}"#
                return (MockURLProtocol.jsonApiResponse(url: request.url!, status: 403), Data(body.utf8))
            }
            await self.assertRegistration(fails: .accessRefused(refusal))
            XCTAssertEqual(MockURLProtocol.recordedRequests.count, 1)
        }
    }

    func test_rateLimit_isRetried() async throws {
        Self.respond([429, 201])
        try await DeviceRegistration.register(self.device, with: self.client(), pause: .zero)
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 2)
    }

    func test_deviceName_isCleanedAndLimited() {
        XCTAssertEqual(DeviceIdentity(deviceId: "a", name: " Bodo\u{0}s\niPhone ").name, "Bodo s iPhone")
        XCTAssertEqual(DeviceIdentity(deviceId: "a", name: "").name, "iPhone")
        XCTAssertEqual(DeviceIdentity(deviceId: "a", name: String(repeating: "ä", count: 80)).name.count, 64)
    }

    func test_displayName_prefersTheFormattedName() {
        XCTAssertEqual(UserMeResource(id: "1", username: "u", formattedName: "Dr. A B").displayName, "Dr. A B")
        XCTAssertEqual(UserMeResource(id: "1", username: "u", givenName: "A", familyName: "B").displayName, "A B")
        XCTAssertEqual(UserMeResource(id: "1", username: "u").displayName, "u")
    }

    func test_signedInUser_readsUsersMe() async throws {
        MockURLProtocol.handler = { request in
            let body = #"{"data":{"type":"users","id":"u1","attributes":{"username":"test_autor","formatted-name":"Test Autor"}}}"#
            return (MockURLProtocol.jsonApiResponse(url: request.url!), Data(body.utf8))
        }
        let user = try await self.client().signedInUser()
        XCTAssertEqual(user.displayName, "Test Autor")
        XCTAssertEqual(MockURLProtocol.recordedRequests.first?.url?.path, "/jsonapi.php/v1/users/me")
    }

    private func assertRegistration(fails expected: DeviceRegistrationError, line: UInt = #line) async {
        do {
            try await DeviceRegistration.register(self.device, with: self.client(), attempts: 3, pause: .zero)
            XCTFail("expected \(expected)", line: line)
        } catch {
            XCTAssertEqual(error as? DeviceRegistrationError, expected, line: line)
        }
    }

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1_024)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
