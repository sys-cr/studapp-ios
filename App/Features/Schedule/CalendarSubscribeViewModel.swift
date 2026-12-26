//
//  CalendarSubscribeViewModel.swift
//  App / Features / Schedule
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  View model for "subscribe personal calendar".
//
//  Two ways to the same subscription, decided by the institution's
//  discovery:
//
//    - With the feature `icalKey` the app-connect plugin hands the key
//      out (`IcalKeyCapability`): one action, no browser, no copying.
//      The key is cached in the keychain and can be reset, which stops
//      every subscription built on it.
//    - Without it the manual way remains: open the Stud.IP publish page
//      (`dispatch.php/calendar/calendar/publish`), where the person
//      creates the key, and paste it here. A route that answers 404
//      although it was announced switches the sheet to this way.
//
//  Either way the app persists the key in the keychain per `orgId`,
//  builds `webcal://…/dispatch.php/ical/index/<key>` and hands it to the
//  system calendar, which polls the feed on its own.
//
//  Architecture:
//    - `@Observable @MainActor` class, thin (analogous to
//      `MessageComposerViewModel`).
//    - The route is reached through two closures, so the sheet can be
//      driven without a server.
//

import Foundation
import StudIpCore
import StudIpPlatform

@MainActor
@Observable
final class CalendarSubscribeViewModel {
    // MARK: - Inputs

    /// Asks the plugin for the person's key.
    typealias FetchSubscription = @Sendable (_ orgId: String) async -> IcalKeyAnswer

    /// Drops the key in Stud.IP; `false` when that did not work.
    typealias ResetKey = @Sendable (_ orgId: String) async -> Bool

    private let icalKeyStore: ICalKeyStore
    private let sessionStateRepository: any SessionStateRepository
    private let fetchSubscription: FetchSubscription
    private let resetKeyInStudIp: ResetKey

    // MARK: - State

    /// Currently entered / stored iCal key. Prefilled from the
    /// keychain on sheet open.
    var key: String = ""

    /// `nil` when the key is syntactically OK. Localization key for
    /// inline validation hints.
    private(set) var validationMessageKey: String?

    /// `true` when the sheet has successfully loaded its current org
    /// context (base URL for the Stud.IP profile + webcal URL).
    private(set) var profileURL: URL?

    /// Installation root of the signed-in site, which the webcal URL is
    /// built below.
    private(set) var siteRoot: URL?

    /// Active org ID – set by the caller via ``bind(orgId:)``.
    private(set) var orgId: String?

    /// `true` when the institution announced the key route, so the sheet
    /// is one action instead of three steps.
    private(set) var isKeyFromStudIp = false

    /// `true` while the key is being fetched or reset; the action is
    /// blocked for that time so a second tap cannot open two dialogs.
    private(set) var isWorking = false

    /// Localization key of the hint about the last failed attempt, `nil`
    /// while nothing failed.
    private(set) var errorMessageKey: String?

    /// `true` once the key was reset, until the next attempt to subscribe.
    private(set) var isKeyReset = false

    /// Localization key of a hint above the manual steps, set when the
    /// route turned out to be gone and the sheet switched to them.
    private(set) var noticeMessageKey: String?

    // MARK: - Init

    init(
        icalKeyStore: ICalKeyStore,
        sessionStateRepository: any SessionStateRepository,
        fetchSubscription: @escaping FetchSubscription = { _ in .unavailable },
        resetKey: @escaping ResetKey = { _ in false }
    ) {
        self.icalKeyStore = icalKeyStore
        self.sessionStateRepository = sessionStateRepository
        self.fetchSubscription = fetchSubscription
        self.resetKeyInStudIp = resetKey
    }

    // MARK: - Binding

    /// Binds an org and loads the keychain-stored key (if any) plus
    /// the Stud.IP profile URL from the `SessionState` snapshot.
    func bind(orgId: String) async {
        self.orgId = orgId
        // The hints belong to an earlier visit to the sheet.
        self.errorMessageKey = nil
        self.noticeMessageKey = nil
        self.isKeyReset = false

        // Prefill the key (if already stored).
        if let stored = icalKeyStore.load(forOrgId: orgId) {
            self.key = stored
        }

        // Build the Stud.IP profile URL from the org snapshot.
        // `jsonApiBaseUrl` is `<root>/jsonapi.php/v1/` – the installation
        // root comes from it, a path the site is installed below
        // included, and the Stud.IP path of the publish page is resolved
        // against that root.
        if let session = try? await sessionStateRepository.loadCurrentSession(),
           let snapshot = session.decodeOrgSnapshot() {
            self.siteRoot = SiteURLs.root(ofJsonApiBase: snapshot.jsonApiBaseUrl)
            self.profileURL = Self.makeProfileURL(jsonApiBaseUrl: snapshot.jsonApiBaseUrl)
            self.isKeyFromStudIp = IcalKeyCapability.isEnabled(for: snapshot)
        }
    }

    /// Fetches the key from Stud.IP and keeps it in the keychain. Called
    /// when the person asks for the subscription, not on opening the
    /// sheet: the route creates a key where none exists, and that is a
    /// standing read access to the calendar nobody should get by just
    /// looking at the screen.
    ///
    /// Returns the `webcal://` URL to hand to the system calendar, `nil`
    /// when the route did not answer or the site cannot be subscribed to.
    func subscriptionFromStudIp() async -> URL? {
        guard let orgId, self.isWorking == false else { return nil }
        self.isWorking = true
        self.isKeyReset = false
        defer { self.isWorking = false }

        let epoch = SessionEpoch.shared.current
        let answer = await self.fetchSubscription(orgId)
        // The key belongs to the account that has signed out meanwhile.
        guard SessionEpoch.shared.isCurrent(epoch) else { return nil }
        let subscription: IcalSubscription
        switch answer {
        case let .key(received):
            subscription = received
        case .tooManyNewKeys:
            self.errorMessageKey = "feat.schedule.subscribe.error.too_many_keys"
            return nil
        case .switchedOff:
            // The discovery is cached, so the route can be gone although it
            // was announced; the manual way through the publish page works
            // on every site.
            self.errorMessageKey = nil
            self.noticeMessageKey = "feat.schedule.subscribe.notice.manual"
            self.isKeyFromStudIp = false
            return nil
        case .unavailable:
            self.errorMessageKey = "feat.schedule.subscribe.error.fetch_failed"
            return nil
        }
        self.errorMessageKey = nil
        self.key = subscription.key
        // Cached so the next subscription, on another device of the same
        // person or after a reinstall, costs no round trip – and so the
        // manual field is filled if the route goes away.
        try? self.icalKeyStore.save(subscription.key, forOrgId: orgId)

        // The plugin builds the address from the site it is served at; we
        // keep the app's own rule as the fallback for a site it could not
        // build one for.
        let url = subscription.subscribeUrl ?? self.makeWebcalURL()
        if url == nil { self.errorMessageKey = "feat.schedule.subscribe.error.not_subscribable" }
        return url
    }

    /// Drops the key in Stud.IP and here, which stops every subscription
    /// built on it. The next ask fetches a new one.
    func resetKey() async {
        guard let orgId, self.isWorking == false else { return }
        self.isWorking = true
        defer { self.isWorking = false }

        let epoch = SessionEpoch.shared.current
        let isReset = await self.resetKeyInStudIp(orgId)
        guard SessionEpoch.shared.isCurrent(epoch) else { return }
        guard isReset else {
            self.errorMessageKey = "feat.schedule.subscribe.error.reset_failed"
            return
        }
        self.errorMessageKey = nil
        self.isKeyReset = true
        self.key = ""
        self.validationMessageKey = nil
        try? self.icalKeyStore.delete(forOrgId: orgId)
    }

    // MARK: - Actions

    /// Validates the input and writes the key to the keychain.
    /// Returns `true` when valid + stored.
    @discardableResult
    func saveKeyToKeychain() -> Bool {
        guard let orgId else { return false }
        let trimmed = self.key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidKey(trimmed) else {
            self.validationMessageKey = "feat.schedule.subscribe.error.invalid_key"
            return false
        }
        do {
            try self.icalKeyStore.save(trimmed, forOrgId: orgId)
            self.key = trimmed
            self.validationMessageKey = nil
            return true
        } catch {
            self.validationMessageKey = "feat.schedule.subscribe.error.keychain"
            return false
        }
    }

    /// Generates the `webcal://` URL for the iOS system subscribe
    /// dialog. `nil` when the key is invalid, the site root is not
    /// bound or not plain https (see ``makeWebcalURL(siteRoot:key:)``).
    func makeWebcalURL() -> URL? {
        guard let siteRoot else { return nil }
        return Self.makeWebcalURL(siteRoot: siteRoot, key: self.key)
    }

    // MARK: - Helpers

    /// Builds `webcal://<host><root path>dispatch.php/ical/index/<KEY>`
    /// (Stud.IP `app/controllers/ical.php`) below the installation root
    /// `siteRoot`, so a site installed below a path keeps it. The calendar
    /// app fetches webcal over https on the default port, so only an https
    /// root without a port or with 443 qualifies; anything else yields
    /// `nil` instead of a link that would silently point somewhere else.
    static func makeWebcalURL(siteRoot: URL, key: String) -> URL? {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidKey(trimmed) else { return nil }
        return SiteURLs.webcal("dispatch.php/ical/index/\(trimmed)", below: siteRoot)
    }

    /// 6 to 32 characters `[A-Za-z0-9]`, the rule of the app-connect
    /// route: the core's `IcalExport::makeKey()` makes 8, the plugin 32.
    static func isValidKey(_ candidate: String) -> Bool {
        guard (6 ... 32).contains(candidate.count) else { return false }
        // Strictly ASCII [A-Za-z0-9]: `Character.isLetter`/`.isNumber` also accept
        // non-ASCII scripts (umlauts, full-width or Arabic-Indic digits), which the
        // Stud.IP key never contains and which would corrupt the iCal URL path.
        return candidate.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    /// Turns `https://hs.example/studip/jsonapi.php/v1/` into the profile
    /// URL `https://hs.example/studip/dispatch.php/calendar/calendar/publish`.
    static func makeProfileURL(jsonApiBaseUrl: URL) -> URL? {
        guard let root = SiteURLs.root(ofJsonApiBase: jsonApiBaseUrl) else { return nil }
        return SiteURLs.page("dispatch.php/calendar/calendar/publish", below: root)
    }
}
