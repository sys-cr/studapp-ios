//
//  DeviceRegistration.swift
//  StudIpCore / Connect
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  After a browser sign-in the app registers itself with app-connect
//  (`POST /jsonapi.php/v1/app-connect/devices`), which binds the calling
//  token to a device in the person's device list. Only then is the device
//  visible and removable in the Stud.IP profile, so the app opens its main
//  view only after the registration succeeded. A pairing code registers
//  the device while it is redeemed and needs no second step.
//

import Foundation

/// Why the registration did not succeed.
public enum DeviceRegistrationError: Error, Equatable, Sendable {
    /// The person may not use the app at this instance; retrying cannot help.
    case accessRefused(AccessRefusal)
    /// The instance refused it for good (no app token, wrong client,
    /// invalid device data); retrying cannot help.
    case rejected(status: Int)
    /// Network or server trouble on every attempt.
    case unreachable
}

/// Registers a device with the app-connect plugin.
public enum DeviceRegistration {
    /// JSON:API type of the device resource.
    public static let type = "app-connect-devices"
    /// Route below the JSON:API base.
    public static let path = "app-connect/devices"

    /// Registers `device` with the token `client` sends. `201` and `409`
    /// (this sign-in is registered already) both count as success; network
    /// and server errors are retried `attempts` times in total.
    public static func register(
        _ device: DeviceIdentity,
        with client: JsonApiClient,
        attempts: Int = 3,
        pause: Duration = .seconds(1)
    ) async throws {
        let body = JsonApiWriteBody(type: self.type, attributes: [
            "device-id": .string(device.deviceId),
            "device-name": .string(device.name),
            "platform": .string(DeviceIdentity.platform)
        ])
        for attempt in 1 ... max(1, attempts) {
            do {
                // Failures are retried here and shown by the connect screen.
                _ = try await ServerProblemHold.silently {
                    try await client.post(DeviceResource.self, body: body, at: self.path)
                }
                return
            } catch let error as JsonApiError where error.status == 409 {
                return
            } catch let error as JsonApiError where self.isPermanent(error.status) {
                throw error.appAccessRefusal.map(DeviceRegistrationError.accessRefused)
                    ?? .rejected(status: error.status)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                guard attempt < attempts else { break }
                try await Task.sleep(for: pause * attempt)
            }
        }
        throw DeviceRegistrationError.unreachable
    }

    /// Client errors other than a rate limit do not go away by retrying.
    static func isPermanent(_ status: Int) -> Bool {
        (400 ..< 500).contains(status) && status != 408 && status != 429
    }

    /// The created device, as the plugin answers it.
    struct DeviceResource: JsonApiResource {
        static let type = DeviceRegistration.type
        let id: String
    }
}

public extension UserMeResource {
    /// The name to greet the person with after connecting: the formatted
    /// name, else given and family name, else the login name.
    var displayName: String {
        let joined = [self.givenName, self.familyName].filter { $0.isEmpty == false }.joined(separator: " ")
        return [self.formattedName, joined, self.username].first { $0.isEmpty == false } ?? ""
    }
}

public extension JsonApiClient {
    /// The signed-in person (`GET /users/me`), shown after connecting so the
    /// person sees whose account the device now uses.
    func signedInUser() async throws -> UserMeResource {
        let document = try await self.fetch(UserMeResource.self, at: "users/me")
        switch document.data {
        case let .single(user):
            return user
        case let .collection(users):
            guard let user = users.first else {
                throw JsonApiError(status: -1, code: "no_user", title: "users/me returned no user")
            }
            return user
        }
    }
}
