//
//  StorageInventory.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Every place the app and its extensions persist something, which source
//  files write there, and what happens to it at sign-out. Two tests read it:
//  `StorageInventoryGuardTests` fails when a source file starts using a
//  storage API without being listed here, and `SessionTeardownStorageTests`
//  fails when a location marked "cleared at logout" is not seeded and
//  checked by the real-storage teardown run. A new storage location
//  therefore cannot slip past the logout unnoticed.
//

import Foundation

enum StorageInventory {
    /// What sign-out does to a location.
    enum Lifecycle: Equatable {
        /// Emptied by the named `SessionTeardownService` step; the real-storage
        /// teardown test seeds and verifies it.
        case clearedAtLogout(step: String)
        /// Kept on purpose – device settings without account data.
        case retained(reason: String)
        /// Owned and emptied by the system; the app has no read access to
        /// verify it.
        case systemManaged(reason: String)
    }

    /// One storage location.
    struct Location {
        let id: String
        /// Repository-relative paths of the source files that write here.
        let sources: [String]
        let lifecycle: Lifecycle
    }

    /// Source patterns that mean "this file persists something". Matched
    /// against code lines, not comments.
    static let storageAPIs = [
        "UserDefaults(",
        "UserDefaults.standard",
        "UserDefaults = .standard",
        "@AppStorage",
        "temporaryDirectory",
        "NSTemporaryDirectory",
        "NSUserActivity(",
        "SecItemAdd",
        "CSSearchableIndex",
        "applicationSupportDirectory",
        "cachesDirectory",
        "documentDirectory",
        "group.de.studapp2.open",
        "NSPersistentContainer("
    ]

    /// Directories the guard scans.
    static let scannedRoots = [
        "App",
        "Extensions",
        "Packages/StudIpCore/Sources",
        "Packages/StudIpPlatform/Sources",
        "Packages/StudIpUI/Sources"
    ]

    static let locations: [Location] = [
        Location(
            id: "coreData",
            sources: ["Packages/StudIpPlatform/Sources/StudIpPlatform/Persistence/PersistenceController.swift"],
            lifecycle: .clearedAtLogout(step: "coreDataWipe")
        ),
        Location(
            id: "keychainTokens",
            sources: ["Packages/StudIpPlatform/Sources/StudIpPlatform/Auth/KeychainTokenStorage.swift"],
            lifecycle: .clearedAtLogout(step: "revokeTokens")
        ),
        Location(
            id: "keychainICalKey",
            sources: ["Packages/StudIpPlatform/Sources/StudIpPlatform/Auth/ICalKeyStore.swift"],
            lifecycle: .clearedAtLogout(step: "calendarKey")
        ),
        Location(
            id: "keychainDeviceId",
            sources: ["Packages/StudIpPlatform/Sources/StudIpPlatform/Auth/KeychainOrgValue.swift"],
            lifecycle: .clearedAtLogout(step: "deviceId")
        ),
        Location(
            id: "keychainAppAttestKey",
            sources: ["Packages/StudIpPlatform/Sources/StudIpPlatform/Auth/KeychainOrgValue.swift"],
            lifecycle: .clearedAtLogout(step: "appAttestKey")
        ),
        Location(
            id: "offlineFileCache",
            sources: ["Packages/StudIpCore/Sources/StudIpCore/Files/FileDownloadService.swift"],
            lifecycle: .clearedAtLogout(step: "fileCache")
        ),
        Location(
            id: "tmpExports",
            sources: [
                "App/Shared/TemporaryExport.swift",
                "App/Shell/DeviceTraces.swift",
                "Packages/StudIpCore/Sources/StudIpCore/JsonApi/URLSession+Portable.swift"
            ],
            lifecycle: .clearedAtLogout(step: "deviceTraces")
        ),
        // Per-account UserDefaults entries, among them the activity-stream
        // baseline of the background refresh (`BackgroundSyncSettings`) and
        // the courses whose enrolment is still open
        // (`PendingEnrolmentStore`), and since when App Attest has been
        // failing (`AppAttestOutageLog`).
        Location(
            id: "tenantDefaults",
            sources: [
                "App/Features/Courses/CoursesViewModel.swift",
                "App/Shared/AnnouncementReadStateStore.swift",
                "App/Shared/HiddenAuthorsStore.swift",
                "App/Shell/DeviceTraces.swift",
                "Packages/StudIpPlatform/Sources/StudIpPlatform/Auth/AppAttest/AppAttestOutageLog.swift",
                "Packages/StudIpPlatform/Sources/StudIpPlatform/Mensa/MensaPreferenceRepository.swift",
                "Packages/StudIpPlatform/Sources/StudIpPlatform/Sync/BackgroundSyncSettings.swift",
                "Packages/StudIpPlatform/Sources/StudIpPlatform/Sync/PendingEnrolmentStore.swift"
            ],
            lifecycle: .clearedAtLogout(step: "deviceTraces")
        ),
        Location(
            id: "unfinishedChats",
            sources: ["Packages/StudIpPlatform/Sources/StudIpPlatform/Sync/FileBlubberDraftStore.swift"],
            lifecycle: .clearedAtLogout(step: "deviceTraces")
        ),
        Location(
            id: "mensaCache",
            sources: ["Packages/StudIpPlatform/Sources/StudIpPlatform/OpenMensa/MensaCacheStore.swift"],
            lifecycle: .clearedAtLogout(step: "deviceTraces")
        ),
        Location(
            id: "pinsAndLayout",
            sources: [
                "Packages/StudIpPlatform/Sources/StudIpPlatform/Preferences/PinnedCoursesRepository.swift",
                "Packages/StudIpPlatform/Sources/StudIpPlatform/Preferences/HomeLayoutRepository.swift",
                "Packages/StudIpPlatform/Sources/StudIpPlatform/Preferences/CourseColorChoices.swift",
                "Packages/StudIpPlatform/Sources/StudIpPlatform/Preferences/CourseLayoutRepository.swift"
            ],
            lifecycle: .clearedAtLogout(step: "preferences")
        ),
        Location(
            id: "syncCapabilities",
            sources: ["Packages/StudIpCore/Sources/StudIpCore/Sync/SyncCapabilityStore.swift"],
            lifecycle: .clearedAtLogout(step: "syncCapabilities")
        ),
        Location(
            id: "widgetSnapshot",
            sources: [
                "App/Shell/WidgetAppGroupWriter.swift",
                "Extensions/Widgets/Bundle/WidgetSharedStore.swift"
            ],
            lifecycle: .clearedAtLogout(step: "widgetCache")
        ),
        Location(
            id: "fileProviderContext",
            sources: ["Packages/StudIpPlatform/Sources/StudIpPlatform/FileProvider/FileProviderContext.swift"],
            lifecycle: .clearedAtLogout(step: "fileProvider")
        ),
        Location(
            id: "spotlight",
            sources: ["Packages/StudIpPlatform/Sources/StudIpPlatform/Spotlight/SpotlightIndexer.swift"],
            lifecycle: .clearedAtLogout(step: "spotlight")
        ),
        Location(
            id: "userActivities",
            sources: ["App/Handoff/HandoffActivity.swift"],
            lifecycle: .systemManaged(
                reason: "saved activities are deleted by `deviceTraces`, but no API lists them to verify"
            )
        ),
        Location(
            id: "fileProviderScratch",
            sources: ["Extensions/FileProvider/FileProviderExtension.swift"],
            lifecycle: .systemManaged(reason: "the extension's temp area goes with the domain `fileProvider` removes")
        ),
        Location(
            id: "pendingPurgeMarker",
            sources: ["App/Shell/PendingPurge.swift"],
            lifecycle: .retained(
                reason: "written by the logout itself: org slugs and a flag for purges still owed, removed once they ran"
            )
        ),
        Location(
            id: "installKeychainMarker",
            sources: ["Packages/StudIpPlatform/Sources/StudIpPlatform/Auth/KeychainInstallReset.swift"],
            lifecycle: .retained(
                reason: "per-install flag that the Keychain items of a previous install were checked; no account data"
            )
        ),
        Location(
            id: "disclaimerConfirmations",
            sources: ["Packages/StudIpCore/Sources/StudIpCore/Connect/DisclaimerConfirmationStore.swift"],
            lifecycle: .retained(
                reason: "confirmed notice version per site, so signing in again does not repeat it; erasing all local data drops it"
            )
        ),
        Location(
            id: "freshSignInFlag",
            sources: ["Packages/StudIpPlatform/Sources/StudIpPlatform/Auth/FreshSignIn.swift"],
            lifecycle: .retained(reason: "set by the logout itself so the next sign-in skips shared cookies")
        ),
        Location(
            id: "unfinishedSignIn",
            sources: ["Packages/StudIpPlatform/Sources/StudIpPlatform/Auth/UnfinishedSignIn.swift"],
            lifecycle: .retained(reason: "names a site only while its sign-in runs; gone before a session exists")
        ),
        Location(
            id: "devicePreferences",
            sources: [
                "App/StudAppApp.swift",
                "App/RootView.swift",
                "App/MainTabShellModel.swift",
                "App/AppDependencies+Factory.swift",
                "App/Theme/ColorSchemeProvider.swift",
                "App/Features/Settings/SettingsView.swift",
                "App/Features/Settings/AppearanceSettingsView.swift",
                "App/Features/Settings/SettingsSubpages.swift",
                "App/Spotlight/SpotlightPreference.swift",
                "App/Shared/SessionReminders.swift",
                "Packages/StudIpPlatform/Sources/StudIpPlatform/Localization/AppLanguagePreference.swift",
                "Packages/StudIpPlatform/Sources/StudIpPlatform/Sync/BackgroundSyncSettings.swift"
            ],
            lifecycle: .retained(
                reason: "appearance, colour scheme, language, analytics opt-in, iPhone search, reminder and sync toggles – no account data"
            )
        )
    ]

    /// Every source file the inventory accounts for.
    static var listedSources: Set<String> {
        Set(self.locations.flatMap(\.sources))
    }

    /// Ids of the locations the logout has to leave empty.
    static var clearedAtLogout: Set<String> {
        Set(self.locations.compactMap { location in
            if case .clearedAtLogout = location.lifecycle { return location.id }
            return nil
        })
    }
}
