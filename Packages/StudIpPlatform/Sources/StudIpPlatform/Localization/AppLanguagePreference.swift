//
//  AppLanguagePreference.swift
//  StudIpPlatform / Localization
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Optional user preference: let the app follow the language the user
//  uses Stud.IP in instead of the iOS system language. Stud.IP's JSON:API
//  does not carry it; the app-connect plugin does
//  (`app-connect/user-language`, discovery feature `userLanguage`).
//
//  ## UserDefaults keys
//
//  - `settings.followStudIpLanguage` (Bool, default `false`) – the
//    user-controlled toggle in `SettingsView`. iOS-HIG-konform: the app
//    follows the system language unless the user explicitly opts in.
//
//  - `settings.studIpPreferredLanguage` (String, optional) – the
//    last-known Stud.IP language mapped to BCP-47 (`de`, `en`, …).
//    Written **every** time the profile sync reads it from the plugin –
//    regardless of whether the toggle is on. This way flipping the
//    toggle from off → on immediately has a value to use, without
//    waiting for the next sync.
//
//  - `settings.studIpLanguageApplied` (String, optional) – the language
//    this preference wrote to `AppleLanguages`, so switching the toggle
//    off removes exactly that override again.
//
//  ## Apply-on-launch mechanism
//
//  `applyOnLaunch()` is called from `StudAppApp.init()`. When the
//  toggle is on and a resolved language is stored, it writes
//  `["<lang>"]` into the `AppleLanguages` UserDefaults key.
//
//  This is the same mechanism iOS itself uses for the
//  Settings → App → Sprache picker: the change takes effect on the
//  **next** app launch. SwiftUI's `Localizable.xcstrings` lookup goes
//  through `Bundle.main.preferredLocalizations`, which is read once
//  at app launch and cached for the process lifetime. Setting
//  `AppleLanguages` later in the run cannot retroactively change the
//  bundle's localization choice.
//
//  The `SettingsView` toggle therefore shows a footer hint that the
//  language switch becomes active after the next app start – matching
//  the iOS-Settings.app experience.
//
//  ## Stud.IP → BCP-47 mapping
//
//  Stud.IP uses gettext-style locale codes (`de_DE`, `en_GB`, `fr_FR`,
//  `es_ES`, …). The app currently only ships German + English
//  localizations, so anything that does not map to `de` or `en` falls
//  back to `nil` – the system locale stays in charge.
//
//  ## Default app language for non-German iOS systems
//
//  The app's `CFBundleDevelopmentRegion` (`Config/Info.plist`) is set
//  to `en`. iOS's bundle-localization resolver uses that as the
//  fallback when none of the user's `Locale.preferredLanguages` match
//  one of the bundle's localizations. So in practice:
//
//  - iOS system language is German variant (`de-DE`, `de-CH`, `de-AT`)
//    → bundle picks `de` → app renders in German.
//  - iOS system language is English variant → bundle picks `en` → app
//    renders in English.
//  - iOS system language is anything else (French, Spanish, …) → no
//    matching localization → fallback `en` → **app renders in English**.
//  - User explicitly sets a per-app language in iOS Settings → StudApp →
//    Sprache → that choice wins via `AppleLanguages` UserDefaults.
//  - This file's toggle is on AND a resolved Stud.IP language is
//    stored → that wins on the *next* app launch (the most explicit
//    user signal).
//

import Foundation

/// User preference: app language follows Stud.IP profile.
///
/// Static surface intentionally – there is exactly one effective
/// app-language preference, persisted in `UserDefaults.standard`.
public enum AppLanguagePreference {
    // MARK: - UserDefaults keys

    /// The opt-in toggle. `false` (default) ⇒ app respects the iOS
    /// system language; `true` ⇒ app uses
    /// ``resolvedStudIpLanguage`` on next launch.
    public static let followKey = "settings.followStudIpLanguage"

    /// Last-known Stud.IP `preferred-language` mapped to BCP-47
    /// (`de`, `en`). Empty string or missing ⇒ no override available.
    public static let resolvedKey = "settings.studIpPreferredLanguage"

    /// The system UserDefaults key iOS reads at launch to pick the
    /// bundle's localization. Apple-internal; documented behaviour but
    /// no public API beyond writing the array directly.
    public static let appleLanguagesKey = "AppleLanguages"

    /// The language this preference last wrote to `AppleLanguages`, so
    /// switching the toggle off can take exactly that override back.
    public static let appliedKey = "settings.studIpLanguageApplied"

    // MARK: - Public surface

    /// Whether the toggle is on. Bound from `SettingsView` via
    /// `@AppStorage(AppLanguagePreference.followKey)`.
    public static var followStudIpLanguage: Bool {
        get { UserDefaults.standard.bool(forKey: self.followKey) }
        set { UserDefaults.standard.set(newValue, forKey: self.followKey) }
    }

    /// Last-known BCP-47 language stored for this Stud.IP account
    /// (`de` / `en` / empty). Set by ``storeStudIpLanguage(_:)``
    /// from the profile sync; read by `applyOnLaunch()` and by
    /// `SettingsView` for the explanatory subtitle.
    public static var resolvedStudIpLanguage: String? {
        let value = UserDefaults.standard.string(forKey: self.resolvedKey) ?? ""
        return value.isEmpty ? nil : value
    }

    /// Stores the Stud.IP locale (`de_DE`, `en_GB`, …) after mapping it
    /// to BCP-47. Called by the profile sync **every time** the plugin
    /// reports the language – independently of the toggle, so a later
    /// opt-in has a value to use immediately.
    ///
    /// `nil` or empty input is treated as "Stud.IP did not tell us";
    /// the previously stored value is kept.
    public static func storeStudIpLanguage(_ studIpLocale: String?) {
        guard let mapped = mapStudIpLocale(studIpLocale), !mapped.isEmpty else {
            return
        }
        UserDefaults.standard.set(mapped, forKey: self.resolvedKey)
    }

    /// Called from `StudAppApp.init()` before any SwiftUI body runs.
    /// If the toggle is on and a resolved language is stored, writes
    /// it to `AppleLanguages`. The next bundle load (= next app
    /// launch) will then pick the matching `Localizable.xcstrings`
    /// variant. With the toggle off, an override this preference wrote
    /// earlier is removed again, so the system language is back in charge;
    /// a language the person picked in iOS Settings stays untouched.
    ///
    /// Writes only on a change, so the UserDefaults backing store does
    /// not churn on every launch.
    ///
    /// - Parameters:
    ///   - defaults: The store that holds the preference.
    ///   - domain: The name of the app's own domain in `defaults`. Only an
    ///     entry there is a language set for the app; a lookup through
    ///     `defaults` also finds the system list.
    public static func applyOnLaunch(
        defaults: UserDefaults = .standard,
        domain: String? = Bundle.main.bundleIdentifier
    ) {
        let ownEntries = domain.flatMap { defaults.persistentDomain(forName: $0) }
        let current = ownEntries?[self.appleLanguagesKey] as? [String] ?? []
        let applied = defaults.string(forKey: self.appliedKey)
        let resolved = (defaults.string(forKey: self.resolvedKey)).flatMap { $0.isEmpty ? nil : $0 }

        if defaults.bool(forKey: self.followKey), let lang = resolved {
            if current.first != lang {
                defaults.set([lang], forKey: self.appleLanguagesKey)
                defaults.set(lang, forKey: self.appliedKey)
            }
            return
        }
        guard let applied else { return }
        if current == [applied] {
            defaults.removeObject(forKey: self.appleLanguagesKey)
        }
        defaults.removeObject(forKey: self.appliedKey)
    }

    // MARK: - Mapping

    /// Maps a Stud.IP gettext-style locale (`de_DE`, `en_GB`, …) to a
    /// BCP-47 base language tag that matches one of the app's bundled
    /// `Localizable.xcstrings` variants. Returns `nil` for unsupported
    /// languages – the caller keeps the previously stored value
    /// (= no behaviour change).
    ///
    /// Currently the app ships **de** and **en**; everything else
    /// falls back to system language by design (no half-translated
    /// experience).
    static func mapStudIpLocale(_ studIpLocale: String?) -> String? {
        guard let raw = studIpLocale?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else { return nil }
        // Stud.IP delivers `de_DE`, `en_GB`, `fr_FR`, … – split on the
        // underscore (or dash for forward-compat) and take the base
        // tag. Lowercase for stable comparison.
        let base = raw
            .split(whereSeparator: { $0 == "_" || $0 == "-" })
            .first
            .map { String($0).lowercased() } ?? ""
        switch base {
        case "de": return "de"
        case "en": return "en"
        default: return nil
        }
    }
}
